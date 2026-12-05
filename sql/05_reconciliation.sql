-- 05_reconciliation: one bridge and one control total per scope in seeds/control_totals.csv
-- (DSNP+MEDICAID = $36,777.88 unchanged; C-SNP = $3,898.85 new, per Tomas Ramirez).
create or replace table recon_bridge as
with cat as (
  select s.scope_name, 1 as step, c.paid_amt from stg_claims c join control_totals s on s.source = c.source
  union all
  select s.scope_name,
         case when c.service_date not between p.period_start and p.period_end then 2
              when c.row_class = 'VOIDED_CLAIM' then 3
              when c.row_class = 'SUPERSEDED_LINE' then 4
              when c.row_class = 'EARLIER_RECEIVED_LINE_NOT_REPLACED' then 5 end,
         c.paid_amt
  from claim_row_class c join control_totals s on s.source = c.source, params p),
defs as (select * from (values
  (1, 'Current report: sum of every raw row'),
  (2, 'Remove rows with service date outside the period'),
  (3, 'Remove claims whose latest version is a void (original + void rows net out)'),
  (4, 'Remove older versions superseded by a later version of the same line'),
  (5, 'Remove earlier-received lines with no later version of that line (rule: only the latest received_date per claim_id is kept)')
) t(step, description)),
amt as (
  select s.scope_name, d.step, d.description,
         round(coalesce(case when d.step = 1 then sum(x.paid_amt) else -sum(x.paid_amt) end, 0), 2) as amount
  from control_totals s cross join defs d
  left join cat x on x.scope_name = s.scope_name and x.step = d.step
  group by s.scope_name, d.step, d.description)
select scope_name, step, description, amount,
       round(sum(amount) over (partition by scope_name order by step), 2) as running_total
from amt order by scope_name, step;

create or replace table recon_summary as
with mine as (
  select s.scope_name, sum(e.paid_amt) v from claims_enriched e join control_totals s on s.source = e.source group by 1),
alt as (   -- sensitivity: latest version per (claim_id, line_no), voided lines excluded
  select s.scope_name, sum(t.paid_amt) v
  from (select *, row_number() over (partition by claim_id, line_no order by received_date desc, freq_code desc) rn
        from stg_claims) t
  join control_totals s on s.source = t.source, params p
  where t.rn = 1 and t.freq_code <> 8 and t.service_date between p.period_start and p.period_end
  group by 1)
select s.scope_name, s.source, s.lobs as lobs_covered, s.control_total,
       coalesce(m.v, 0) as pipeline_total, round(coalesce(m.v, 0) - s.control_total, 2) as diff,
       round((coalesce(m.v, 0) / s.control_total - 1) * 100, 4) as diff_pct, p.tolerance_pct,
       round(s.control_total * (1 - p.tolerance_pct / 100), 2) as lower_bound,
       round(s.control_total * (1 + p.tolerance_pct / 100), 2) as upper_bound,
       (abs(coalesce(m.v, 0) / s.control_total - 1) * 100 <= p.tolerance_pct) as within_tolerance,
       a.v as line_level_alt_total
from control_totals s cross join params p
left join mine m on m.scope_name = s.scope_name left join alt a on a.scope_name = s.scope_name;
