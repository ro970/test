-- 03_member_months: denominator from eligibility, never from claimants.
-- CORE (DSNP, MEDICAID) spans: member counts for month M if enrolled on the LAST day of M; term_date inclusive;
--   blank term_date = open-ended.
-- C-SNP monthly rows: status rules in seeds/status_rules.csv (A and R count, T does not);
--   duplicate rows for one member-month collapse to one.
create or replace table months as
select cast(m as date) month_start, cast(last_day(cast(m as date)) as date) month_end
from params p, generate_series(p.period_start, p.period_end, interval 1 month) t(m);

create or replace table member_months as
select e.member_id, m.month_start, min(e.lob) as lob, count(distinct e.lob) as n_lob, 'SPAN' as src
from stg_elig e
join months m on e.eff_date <= m.month_end and coalesce(e.term_date, date '9999-12-31') >= m.month_end
join lob_seed l on l.lob = e.lob
group by e.member_id, m.month_start
union all
select e.member_id, e.month_start, min(pm.lob), count(distinct pm.lob), 'MONTHLY'
from stg_elig_csnp e
join plan_map pm on pm.plan_code = e.plan_code
join status_rules sr on sr.status = e.status and sr.counts = 1
join lob_seed l on l.lob = pm.lob
join months m on m.month_start = e.month_start
group by e.member_id, e.month_start;

-- sensitivity only (CORE): "enrolled any day in the month"
create or replace table member_months_anyday as
select e.member_id, m.month_start, min(e.lob) as lob
from stg_elig e
join months m on e.eff_date <= m.month_end and coalesce(e.term_date, date '9999-12-31') >= m.month_start
join lob_seed l on l.lob = e.lob
group by e.member_id, m.month_start;
