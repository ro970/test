-- 01_stage: load raw CSVs as text, cast explicitly, normalise member IDs via crosswalk.
create or replace table params as
select cast(snapshot_date as date) snapshot_date, cast(period_start as date) period_start,
       cast(period_end as date) period_end, cast(control_total as decimal(14,2)) control_total,
       cast(tolerance_pct as double) tolerance_pct, cast(runout_days as int) runout_days,
       cast(min_cell as int) min_cell, cast(suppress_small_cells as int) suppress_small_cells
from read_csv('seeds/params.csv', header=true, all_varchar=true);

create or replace table lob_seed as
select upper(trim(lob_code)) lob from read_csv('seeds/lob.csv', header=true, all_varchar=true);

create or replace table xwalk as
select trim(old_member_id) old_member_id, trim(new_member_id) new_member_id,
       try_cast(effective_date as date) effective_date
from read_csv('data/raw/id_crosswalk.csv', header=true, all_varchar=true);

-- resolves chains A->B->C to the final ID (depth capped at 10)
create or replace table xwalk_resolved as
with recursive chain(old_id, cur_id, depth) as (
  select old_member_id, new_member_id, 1 from xwalk
  union all
  select c.old_id, x.new_member_id, c.depth + 1
  from chain c join xwalk x on x.old_member_id = c.cur_id where c.depth < 10)
select old_id as old_member_id, arg_max(cur_id, depth) as member_id from chain group by 1;

create or replace table stg_claims as
select row_number() over () as row_id,
       c.claim_id, cast(c.line_no as int) line_no,
       c.member_id as member_id_raw,
       coalesce(x.member_id, c.member_id) as member_id,
       upper(trim(c.lob)) as lob_claim,
       cast(c.service_date as date) service_date,
       cast(c.received_date as date) received_date,
       nullif(trim(c.rendering_npi), '') rendering_npi,
       c.cpt, cast(c.billed_amt as decimal(12,2)) billed_amt,
       cast(c.paid_amt as decimal(12,2)) paid_amt,
       cast(c.freq_code as int) freq_code
from read_csv('data/raw/claims.csv', header=true, all_varchar=true) c
left join xwalk_resolved x on x.old_member_id = c.member_id;

create or replace table stg_elig as
select coalesce(x.member_id, e.member_id) as member_id, e.member_id as member_id_raw,
       upper(trim(e.lob)) lob, cast(e.eff_date as date) eff_date,
       cast(nullif(trim(e.term_date), '') as date) term_date   -- blank = open-ended
from read_csv('data/raw/eligibility.csv', header=true, all_varchar=true) e
left join xwalk_resolved x on x.old_member_id = e.member_id;

create or replace table stg_providers as
select trim(rendering_npi) rendering_npi, provider_name, group_id,
       cast(eff_from as date) eff_from, try_cast(nullif(trim(eff_to), '') as date) eff_to
from read_csv('data/raw/providers.csv', header=true, all_varchar=true);
