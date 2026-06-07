# Observability and Investigation Answers

## Observability setup

For Hiive, I would build observability around business-impacting availability rather than raw request volume. The system is low frequency, but each transaction can be high value, so the alerting strategy should optimize for correctness, fast diagnosis, and low false positives.

I would instrument four layers:

1. **Customer/API layer**
   - GraphQL request count, error count, p50/p95/p99 latency, operation name, and user/company-safe tags.
   - Synthetic checks against critical user flows.
   - Structured logs with request ID, GraphQL operation, deployment SHA, pod, and error class.

2. **Elixir monolith**
   - APM traces for Phoenix/Plug/Absinthe resolvers.
   - Custom metrics for DBConnection checkout time, queue time, queue drops, pool utilization, and resolver timing.
   - BEAM VM metrics: memory, process count, run queue, reductions, GC pressure.

3. **PostgreSQL/RDS**
   - RDS CPU, memory, read/write latency, IOPS, connections, deadlocks, storage, replication/failover events.
   - Datadog Database Monitoring with `pg_stat_statements` for normalized query latency, query samples, and execution plans.
   - Slow query log and lock/deadlock visibility.

4. **EKS/Kubernetes**
   - Pod availability, restarts, CrashLoopBackOff, pending pods, CPU throttling, memory pressure, HPA events, node readiness.
   - Deployment markers and rollout health.
   - Cluster add-on health: CoreDNS, VPC CNI, kube-proxy, ingress controller if present.

## Crucial critical alerts

These are the alerts I would mark critical:

1. **Elevated 5xx rate on the monolith**
   - Reason: direct customer impact.
   - Page threshold: more than a small absolute number or error budget burn over 5 minutes.

2. **DBConnection queue drops**
   - Reason: this is already a request failure mode and often a precursor to wider outage.
   - Page threshold: any non-zero queue drops over 5 minutes in production.

3. **PostgreSQL connection saturation**
   - Reason: can cause cascading request failures across the whole monolith.
   - Page threshold: >85% max connection usage sustained for 5 minutes.

4. **RDS availability/failover or storage exhaustion**
   - Reason: single primary database failure can impact the whole product.
   - Page threshold: failover event, low free storage, or storage autoscaling failure.

5. **Critical user-flow synthetic failure**
   - Reason: detects user-visible failure even if internal metrics are incomplete.
   - Page threshold: multi-region or repeated failure to load/log in/query key transaction pages.

Non-critical but important alerts:
- GraphQL p95/p99 latency degradation.
- Pod restarts or OOMKilled.
- CPU throttling.
- High RDS CPU/IO latency.
- Deadlocks and long locks.
- Deployment health / failed rollout.

## Investigation: elevated 500s with DBConnection queue drops

The log message is highly specific: requests are being dropped because the Elixir DBConnection pool cannot provide a connection before the queue timeout. Since the issue occurred after a deployment that introduced querying against a new table, my initial hypothesis would be that the new feature increased database connection hold time, query latency, or query concurrency.

I would investigate in this order:

### 1. Confirm the blast radius and customer impact

- Check Datadog service dashboard for 5xx rate, request volume, latency, and affected routes/GraphQL operations.
- Group errors by GraphQL operation, resolver, error class, deployment SHA, pod, and availability zone.
- Compare current error rate with the pre-deploy baseline.
- Check whether the issue is isolated to one operation or global across the monolith.

If the error is causing customer-facing failures, I would consider an immediate rollback or feature flag disable while continuing investigation.

### 2. Correlate with the deployment

- Overlay deploy markers against 500s, DB query latency, RDS connections, CPU, and pod restarts.
- Identify the exact new GraphQL operation/resolver or code path that queries the new table.
- Check whether new code performs N+1 queries, unbounded queries, missing pagination, or queries in a transaction that hold connections longer than expected.

### 3. Inspect database pool behavior

In Datadog and application telemetry I would look for:

- DBConnection checkout time.
- Queue time.
- Queue drops.
- Pool utilization per pod.
- Number of pods multiplied by pool size.
- RDS total connections versus `max_connections`.

This distinguishes two failure modes:

- **Pool too small but DB healthy:** short queries, low RDS pressure, high app queueing.
- **Queries too slow or DB saturated:** increasing query duration, high RDS CPU/IO, lock waits, connection hold time rising.

I would not immediately increase pool size. Increasing the pool can hide the symptom but push more concurrent work into PostgreSQL and worsen contention.

### 4. Use Datadog DBM / pg_stat_statements

I would find the top normalized queries after the deploy by:

- total time,
- mean/p95 duration,
- calls,
- rows returned,
- shared blocks read,
- temp files,
- lock wait time.

Then I would compare the new query against the old baseline. For the new table, I would inspect indexes, row counts, table bloat, autovacuum status, and query plans.

### 5. Run EXPLAIN ANALYZE safely

For the suspected query, I would run:

```sql
EXPLAIN (ANALYZE, BUFFERS)
...
```

I would check for:

- sequential scans on the new table,
- bad row estimates,
- missing composite indexes,
- join filters removing many rows,
- sorts spilling to disk,
- lock waits,
- high heap fetches,
- functions on indexed columns preventing index use.

### 6. Immediate mitigation

Depending on the findings:

- Roll back or disable the feature if customer impact is ongoing.
- Add a missing index concurrently.
- Add pagination/limits.
- Batch or cache expensive lookups.
- Fix N+1 resolver behavior with batching/dataloader.
- Reduce query frequency.
- Tune pool size only after validating RDS can handle the added concurrency.
- Consider increasing `queue_target` only as a temporary degradation strategy, not as the real fix.

### 7. Long-term prevention

- Add a critical alert on DBConnection queue drops.
- Add pre-deploy query review for new tables and high-cardinality joins.
- Add load tests for new GraphQL operations.
- Add resolver-level metrics.
- Add migration checklist: indexes, constraints, explain plans, rollback path, feature flag.

## Investigation: slow PostgreSQL query plan

The query completes in about 41 ms, which is not disastrous by itself, but the shape of the plan shows a clear inefficiency.

The biggest red flag is:

```text
Rows Removed by Join Filter: 361371
```

The final `Hash Left Join` hashes `aggregate_price_graph` only by `company_id`:

```text
Hash Cond: (c0.id = a3.company_id)
Join Filter: (generate_series(...) = a3.price_day)
```

That means PostgreSQL is effectively joining many generated date rows to many aggregate price rows for the company and then discarding hundreds of thousands of candidate pairs because the date does not match. For a chart query that grows with time, this will get worse as the number of days and aggregate rows grows.

I would optimize by making the date equality part of the join key instead of a post-join filter.

Example rewrite:

```sql
WITH days AS (
  SELECT day::date AS price_day
  FROM generate_series(
    date '2022-01-01',
    (now() AT TIME ZONE 'America/New_York')::date,
    interval '1 day'
  ) AS day
),
company_prices AS (
  SELECT
    company_id,
    price_day,
    price
  FROM aggregate_price_graph
  WHERE company_id = $1
)
SELECT
  d.price_day,
  cp.price
FROM days d
LEFT JOIN company_prices cp
  ON cp.price_day = d.price_day
ORDER BY d.price_day;
```

Then add or verify this index:

```sql
CREATE INDEX CONCURRENTLY IF NOT EXISTS
  aggregate_price_graph_company_price_day_idx
ON aggregate_price_graph (company_id, price_day);
```

If `priced_transactions` is also used to aggregate transactions by day, I would avoid repeated runtime aggregation for a chart endpoint if the data is stable enough to pre-aggregate. If runtime aggregation is required, I would create a day column or expression index that matches the query exactly.

Example:

```sql
CREATE INDEX CONCURRENTLY IF NOT EXISTS
  priced_transactions_company_transaction_at_idx
ON priced_transactions (company_id, transaction_at);
```

If the chart groups by New York calendar day, I would prefer a stored generated column or maintained aggregate table for the business day rather than repeatedly applying timezone/date expressions at read time.

I would validate the change with:

```sql
EXPLAIN (ANALYZE, BUFFERS)
...
```

Success criteria:

- the join condition includes both company and day,
- no huge `Rows Removed by Join Filter`,
- index scan uses `(company_id, price_day)`,
- stable execution as the date range grows,
- no unexpected heap reads or sort spills.

## Follow-up: exposing the application without a public EKS endpoint

I would keep the EKS API private. Public users do not need the Kubernetes control plane.

To expose the app, I would use an internet-facing ALB managed by the AWS Load Balancer Controller. The ALB would live in public subnets, terminate TLS using ACM, send access logs to S3, use AWS WAF, and route to private Kubernetes services running on private nodes.

The security boundary is:

- Public internet can reach only the ALB.
- ALB can reach only the app service/pods.
- Nodes remain private.
- EKS API remains private.
- Admin access goes through VPN, SSM, or private CI.

If the organization strictly disallows public subnets in the workload VPC, I would put the public ingress in a separate ingress VPC/account and connect privately to the service VPC using PrivateLink or other controlled private connectivity.
