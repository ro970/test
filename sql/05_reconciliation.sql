-- 05_reconciliation: bridge from the "sum every row" report to finance's control total.
create or replace table recon_bridge as
with q as (select * from claim_row_class c, params p where c.service_date between p.period_start and p.period_end),
steps as (
  select 1 as step, 'Current report: sum of every raw row' as description, sum(paid_amt) as amount from stg_claims
  union all
  select 2, 'Remove rows with service date outside the period', -sum(paid_amt)
    from claim_row_class c, params p where c.service_date not between p.period_start and p.period_end
  union all
  select 3, 'Remove claims whose latest version is a void (original + void rows net out)', -sum(paid_amt)
    from q where row_class = 'VOIDED_CLAIM'
  union all
  select 4, 'Remove older versions superseded by a later version of the same line', -sum(paid_amt)
    from q where row_class = 'SUPERSEDED_LINE'
  union all
  select 5, 'Remove earlier-received lines of the claim with no later version of that line (finance rule keeps only the latest received_date per claim_id)', -sum(paid_amt)
    from q where row_class = 'EARLIER_RECEIVED_LINE_NOT_REPLACED')
select step, description, round(coalesce(amount, 0), 2) as amount,
       round(sum(coalesce(amount, 0)) over (order by step), 2) as running_total
from steps order by step;

create or replace table recon_summary as
with mine as (select sum(paid_amt) v from claims_enriched),
     alt as (   -- sensitivity: latest version per (claim_id, line_no), voided lines excluded
       select sum(paid_amt) v from (
         select *, row_number() over (partition by claim_id, line_no order by received_date desc, freq_code desc) rn
         from stg_claims) t, params p
       where rn = 1 and freq_code <> 8 and service_date between p.period_start and p.period_end)
select p.control_total, m.v as pipeline_total, round(m.v - p.control_total, 2) as diff,
       round((m.v / p.control_total - 1) * 100, 4) as diff_pct, p.tolerance_pct,
       round(p.control_total * (1 - p.tolerance_pct / 100), 2) as lower_bound,
       round(p.control_total * (1 + p.tolerance_pct / 100), 2) as upper_bound,
       (abs(m.v / p.control_total - 1) * 100 <= p.tolerance_pct) as within_tolerance,
       a.v as line_level_alt_total
from params p, mine m, alt a;
