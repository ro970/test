-- 04_pmpm: LOB of a claim = eligibility LOB on the service date (same definition as the denominator).
create or replace table claims_enriched as
with elig as (
  select f.row_id, min(e.lob) as lob_elig, count(distinct e.lob) as n_lob
  from claims_final f
  join stg_elig e on e.member_id = f.member_id and f.service_date >= e.eff_date
                 and f.service_date <= coalesce(e.term_date, date '9999-12-31')
  where f.source = 'CORE'
  group by f.row_id),
grp as (
  select f.row_id, min(p.group_id) as group_id
  from claims_final f
  join stg_providers p on p.rendering_npi = f.rendering_npi and f.service_date >= p.eff_from
                      and f.service_date <= coalesce(p.eff_to, date '9999-12-31')
  where f.source = 'CORE'
  group by f.row_id)
select f.*, date_trunc('month', f.service_date) as month_start,
       -- CORE: LOB from eligibility on service date. C-SNP: LOB from its own claim file; every paid line counts,
       -- including lines outside eligibility (Tomas' definition), which DQ25 reports.
       case when f.source = 'CSNP' then f.lob_claim else coalesce(e.lob_elig, 'NO_ELIGIBILITY') end as lob,
       case when f.source = 'CSNP' then 'OUT_OF_SCOPE' else coalesce(g.group_id, 'UNMAPPED') end as group_id
from claims_final f
left join elig e using (row_id) left join grp g using (row_id), params p
where f.service_date between p.period_start and p.period_end;

create or replace table pmpm_monthly as
with paid as (
  select month_start, lob, sum(paid_amt) paid_amt, count(*) claim_lines
  from claims_enriched group by 1, 2),
mm as (select month_start, lob, count(*) member_months from member_months group by 1, 2)
select strftime(m.month_start, '%Y-%m') as period, m.month_start, m.lob,
       coalesce(p.paid_amt, 0) as paid_amt, coalesce(p.claim_lines, 0) as claim_lines,
       m.member_months,
       round(coalesce(p.paid_amt, 0) / m.member_months, 2) as pmpm,
       (pr.snapshot_date < m.month_start + interval 1 month - interval 1 day + pr.runout_days * interval 1 day) as is_incomplete
from mm m left join paid p using (month_start, lob), params pr;

create or replace table pmpm as
select period, lob, paid_amt, claim_lines, member_months, pmpm,
       case when is_incomplete then 'INCOMPLETE (inside run-out window)' else 'COMPLETE' end as completeness
from pmpm_monthly
union all
select 'Q2 2026', lob, sum(paid_amt), sum(claim_lines), sum(member_months),
       round(sum(paid_amt) / sum(member_months), 2),
       case when bool_or(is_incomplete) then 'INCOMPLETE (inside run-out window)' else 'COMPLETE' end
from pmpm_monthly group by lob
union all
select 'Q2 2026', 'ALL', sum(paid_amt), sum(claim_lines), sum(member_months),
       round(sum(paid_amt) / sum(member_months), 2),
       case when bool_or(is_incomplete) then 'INCOMPLETE (inside run-out window)' else 'COMPLETE' end
from pmpm_monthly
order by 1, 2;

-- provider group view: no member->group attribution exists in the extracts, so group PMPM is shown as a
-- CONTRIBUTION to the LOB PMPM (group paid / LOB member-months). Contributions add up to the LOB PMPM.
create or replace table pmpm_by_group as
with g as (
  select month_start, lob, group_id, sum(paid_amt) paid_amt, count(*) claim_lines,
         count(distinct member_id) n_members
  from claims_enriched where source = 'CORE' group by 1, 2, 3)
select strftime(g.month_start, '%Y-%m') as period, g.lob, g.group_id,
       case when s.small and p.suppress_small_cells = 1 then null else g.paid_amt end as paid_amt,
       case when s.small and p.suppress_small_cells = 1 then null else g.claim_lines end as claim_lines,
       case when s.small and p.suppress_small_cells = 1 then null
            else round(g.paid_amt / mm.member_months, 2) end as pmpm_contribution,
       case when s.small then '<' || p.min_cell else cast(g.n_members as varchar) end as members_with_paid_claims,
       s.small as small_cell
from g join params p on true
cross join lateral (select g.n_members < p.min_cell as small) s
join (select month_start, lob, count(*) member_months from member_months group by 1, 2) mm
  on mm.month_start = g.month_start and mm.lob = g.lob
order by 1, 2, 3;

-- what moved when C-SNP was added: DSNP+MEDICAID only (before) vs all three LOBs (after)
create or replace table pmpm_change_impact as
with m as (select * from pmpm where lob <> 'ALL')
select period,
       sum(paid_amt) filter (where lob <> 'C-SNP') as paid_before,
       sum(member_months) filter (where lob <> 'C-SNP') as member_months_before,
       round(sum(paid_amt) filter (where lob <> 'C-SNP') / sum(member_months) filter (where lob <> 'C-SNP'), 2) as pmpm_before,
       sum(paid_amt) as paid_after, sum(member_months) as member_months_after,
       round(sum(paid_amt) / sum(member_months), 2) as pmpm_after,
       round(sum(paid_amt) / sum(member_months) - sum(paid_amt) filter (where lob <> 'C-SNP') / sum(member_months) filter (where lob <> 'C-SNP'), 2) as pmpm_change
from m group by period order by period;
