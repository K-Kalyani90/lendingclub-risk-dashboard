-- =====================================================================
-- LendingClub Borrower Risk Dashboard
-- Rolling Default Rate by Loan Grade (Snowflake SQL)
-- =====================================================================
-- Purpose: Join loan, borrower, and repayment data, then calculate a
-- rolling 3-month default rate per loan grade using window functions.
-- This powers the "cohort delinquency" and "NPL %" views in the
-- Power BI dashboard.
-- =====================================================================

-- Step 1: Join the core tables and flag bad loans
WITH loan_base AS (
    SELECT
        l.loan_id,
        l.grade,
        l.issue_date,
        l.loan_amnt,
        l.loan_status,
        b.annual_inc,
        b.dti,
        r.total_pymnt,
        CASE
            WHEN l.loan_status IN ('Charged Off', 'Default') THEN 1
            ELSE 0
        END AS is_default
    FROM loans l
    LEFT JOIN borrowers b
        ON l.member_id = b.member_id
    LEFT JOIN repayments r
        ON l.loan_id = r.loan_id
),

-- Step 2: Aggregate to monthly grade-level default rate
monthly_grade_defaults AS (
    SELECT
        grade,
        DATE_TRUNC('month', issue_date) AS issue_month,
        COUNT(*) AS total_loans,
        SUM(is_default) AS defaulted_loans,
        SUM(is_default)::FLOAT / NULLIF(COUNT(*), 0) AS monthly_default_rate
    FROM loan_base
    GROUP BY grade, DATE_TRUNC('month', issue_date)
),

-- Step 3: Apply a rolling 3-month average default rate per grade
rolling_default_rate AS (
    SELECT
        grade,
        issue_month,
        total_loans,
        defaulted_loans,
        monthly_default_rate,
        AVG(monthly_default_rate) OVER (
            PARTITION BY grade
            ORDER BY issue_month
            ROWS BETWEEN 2 PRECEDING AND CURRENT ROW
        ) AS rolling_3mo_default_rate,
        SUM(total_loans) OVER (
            PARTITION BY grade
            ORDER BY issue_month
        ) AS cumulative_loans_issued
    FROM monthly_grade_defaults
)

SELECT
    grade,
    issue_month,
    total_loans,
    defaulted_loans,
    ROUND(monthly_default_rate * 100, 2) AS monthly_default_rate_pct,
    ROUND(rolling_3mo_default_rate * 100, 2) AS rolling_3mo_default_rate_pct,
    cumulative_loans_issued
FROM rolling_default_rate
ORDER BY grade, issue_month;

-- =====================================================================
-- Notes:
-- - The 3-row rolling window (ROWS BETWEEN 2 PRECEDING AND CURRENT ROW)
--   smooths month-to-month noise in default rates, making cohort trends
--   easier to read in the Power BI line chart.
-- - This output feeds the "Delinquency Rate by Cohort by Year" and
--   "NPL %" visuals in the LendingClub dashboard.
-- =====================================================================
