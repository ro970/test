-- 03_member_months: denominator from eligibility spans (never from claimants).
-- Convention (decided, Lucas had no house rule): a member earns a member-month for month M if
-- enrolled on the LAST day of M; term_date inclusive; blank term_date = open-ended;
-- one row per (member, month) so overlaps cannot double count.
create or replace table months as
select cast(m as date) month_start, cast(last_day(cast(m as date)) as date) month_end
from params p, generate_series(p.period_start, p.period_end, interval 1 month) t(m);

create or replace table member_months as
select e.member_id, m.month_start, min(e.lob) as lob, count(distinct e.lob) as n_lob
from stg_elig e
join months m on e.eff_date <= m.month_end and coalesce(e.term_date, date '9999-12-31') >= m.month_end
join lob_seed l on l.lob = e.lob
group by e.member_id, m.month_start;

-- sensitivity only: "enrolled any day in the month"
create or replace table member_months_anyday as
select e.member_id, m.month_start, min(e.lob) as lob
from stg_elig e
join months m on e.eff_date <= m.month_end and coalesce(e.term_date, date '9999-12-31') >= m.month_start
join lob_seed l on l.lob = e.lob
group by e.member_id, m.month_start;
