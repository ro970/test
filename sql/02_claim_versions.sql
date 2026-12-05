-- 02_claim_versions: finance's rule (confirmed by Lucas): latest version of each claim_id by
-- received_date; a claim whose latest version is a void counts as zero.
create or replace table claim_status as
with latest as (select claim_id, max(received_date) latest_received from stg_claims group by 1)
select s.claim_id, l.latest_received,
       count(*) filter (where s.received_date = l.latest_received) as rows_at_latest,
       coalesce(bool_or(s.freq_code = 8) filter (where s.received_date = l.latest_received), false) as final_is_void
from stg_claims s join latest l using (claim_id)
group by s.claim_id, l.latest_received;

-- every raw row gets exactly one class, used for final selection AND the reconciliation bridge
create or replace table claim_row_class as
select s.*, cs.latest_received, cs.final_is_void,
  case
    when cs.final_is_void then 'VOIDED_CLAIM'
    when s.received_date = cs.latest_received then 'FINAL'
    when exists (select 1 from stg_claims t where t.claim_id = s.claim_id and t.line_no = s.line_no
                 and t.received_date > s.received_date) then 'SUPERSEDED_LINE'
    else 'EARLIER_RECEIVED_LINE_NOT_REPLACED'
  end as row_class
from stg_claims s join claim_status cs using (claim_id);

create or replace table claims_final as
select * from claim_row_class where row_class = 'FINAL';
