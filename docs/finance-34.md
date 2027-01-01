# InkChat 3.4 financial tools and limits

## Scope

The phone executes 30 registered operations locally. The model may select a group and call a function, but chat-model costs still apply. No brokerage account, order submission, market login or new server is added. Historical market queries use fixed, allowlisted HTTPS providers and validated security identifiers.

## Operation groups

- Math: expression evaluation, dimensional conversion, dates and independent numeric checks.
- Table: Excel, CSV and TSV selection, grouping, descriptive statistics, regression and chart data.
- Cash: fee schedules, normalized cash flows, return and DCA analysis, PV/FV/PMT/RATE/NPER/NPV/XNPV/IRR/XIRR/MIRR.
- Value: financial ratios, FCFF/FCFE DCF, comparables and dividends.
- Portfolio: FIFO or moving-average lots, portfolio performance, historical VaR/ES, stress tests, rebalance calculations.
- Bond, loan and option: fixed income and convertible-bond calculations, amortization, financing cost, option pricing and Greeks.
- Series and market: indicators, next-open backtests, end-of-day prices, history and disclosed fund NAV.

Tool replies use turn-scoped opaque references. Full data stays on-device and may be handed to another local tool only during that turn.

## Price and source rules

Queries accept a validated, market-prefixed identifier such as sz300750, sh601398, or sh113052. Price requests send only the public identifier and requested data type. They never send a cost basis, lot size, account identifier, attachment or transcript.

Current provider adapters are Tencent and Sina, cross-checked for end-of-day and historical OHLC; Eastmoney Data Center, for quarterly cumulative financial-report summaries marked as awaiting verification; and the requested fund manager's public fund page plus Tiantian Fund, for NAV cross-checking.

For a tradeable security the app labels a result cross-checked only when both price sources agree on date and close. A mismatch, missing history, malformed response or single price source cannot feed other calculations. It does not silently substitute a stale close. Fund NAV is kept separate from an ETF's exchange price. The requested fund code is checked against the manager page.

Prices are unadjusted. History reports missing sessions and warns that splits and cash distributions can affect apparent return. A benchmark, risk-free rate, corporate actions, lot sizes and fees are not invented when absent. A single public quarterly filing summary is never called audited annual cash flow or a forward estimate. Annual reports and issuer filings must be checked before an investment valuation is described as evidence-backed.

The built-in trading calendar matches Shanghai Stock Exchange annual holiday notices for 2025–2027, including make-up weekend closures. A task beyond that interval requires an explicitly supplied calendar. Individual security suspensions are not in the exchange-wide calendar.

## DCF, scenarios and research

DCF checks FCFF/WACC and FCFE/Ke pairing, currency, units, positive terminal cash flow and a discount rate above perpetual growth. It returns a WACC/growth sensitivity matrix. If the model does not supply operating cases, the generated low/base/high values are only a bounded discount-rate and terminal-growth stress with operations held constant. They are labeled as such, not independent forecasts. The matrix can produce an on-device recalculation saved beside the original.

A research turn freezes an independent modelled valuation before looking for institution research. Institution coverage counts only dated, recent search evidence that matches a distinct research-house name. Search-engine metadata cannot prove a report is truly independent or authenticate its contents, so the app labels the result as matched candidates and asks for source review. Fewer than two matches is shown as insufficient coverage. A separate same-model counterargument is clearly labeled and is not represented as an independent analyst.

## Limits and test status

Calculations use bounded decimal arithmetic for ordinary money and expression paths and binary64 with guarded convergence for statistical and nonlinear finance solvers. IRR can have no solution or several solutions. Risk estimates need a meaningful return series and are unstable with very small tail samples. Backtests cannot prove future results and model execution at the next available open with explicit data and cost limitations.

Offline unit tests replay response fixtures for all adapters. This tests parsing and checks. It does not guarantee live-provider availability, provider terms, the phone's network, model function-calling compatibility, on-device performance or a successful device installation. The [HBN-AL00 test report](verification.md) covers an in-place upgrade, live stock, ETF and NAV checks, and on-device computations with simulated model responses. Real model gateways and an end-to-end investment research session remain unverified.
