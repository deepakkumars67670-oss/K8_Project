locals {
  monitor_tags = ["service:hiive-monolith", "env:prod", "team:sre", "managed_by:terraform"]
}

resource "datadog_monitor" "dbconnection_queue_drops" {
  count = var.enable_datadog_monitors ? 1 : 0

  name = "CRITICAL: DBConnection pool queue drops in monolith"
  type = "log alert"

  query = "logs(\"env:prod service:hiive-monolith \\\"DBConnection.ConnectionError\\\" \\\"request was dropped from queue\\\"\").index(\"*\").rollup(\"count\").last(\"5m\") > 0"

  message = <<EOT
Elixir DBConnection queue drops are causing request failures.

Immediate checks:
- correlate with deployment marker
- inspect DB pool saturation and request concurrency
- inspect slow DBM queries and RDS load
- roll back recent DB-heavy change if customer impact is active

${var.datadog_notify}
EOT

  priority = 1
  tags     = local.monitor_tags

  notify_no_data    = false
  renotify_interval = 30
}

resource "datadog_monitor" "http_500_rate" {
  count = var.enable_datadog_monitors ? 1 : 0

  name = "CRITICAL: elevated HTTP 500 rate"
  type = "log alert"

  query = "logs(\"env:prod service:hiive-monolith @http.status_code:[500 TO 599]\").index(\"*\").rollup(\"count\").last(\"5m\") > 10"

  message = <<EOT
The monolith is returning elevated 5xx responses.

This is critical because the platform is low-frequency but high transaction value.
Check recent deployments, GraphQL resolver errors, DB pool errors, RDS health, and pod restarts.

${var.datadog_notify}
EOT

  priority = 1
  tags     = local.monitor_tags

  notify_no_data    = false
  renotify_interval = 30
}

resource "datadog_monitor" "graphql_latency_p95" {
  count = var.enable_datadog_monitors ? 1 : 0

  name = "HIGH: GraphQL p95 latency above SLO"
  type = "query alert"

  # Replace span name with the actual Datadog APM span/resource metric emitted by the Elixir GraphQL layer.
  query = "percentile(last_10m):p95:trace.graphql.execute.duration{env:prod,service:hiive-monolith} > 1"

  message = <<EOT
GraphQL p95 latency is above target.

Triage:
- inspect top GraphQL operations by duration
- correlate with DBM query metrics and slow query samples
- compare pre/post deploy traces
- inspect EKS CPU/memory throttling

${var.datadog_notify}
EOT

  priority = 2
  tags     = local.monitor_tags

  notify_no_data    = false
  renotify_interval = 60
}

resource "datadog_monitor" "postgres_connection_usage" {
  count = var.enable_datadog_monitors ? 1 : 0

  name = "CRITICAL: PostgreSQL connection usage high"
  type = "query alert"

  query = "avg(last_5m):avg:postgresql.percent_usage_connections{env:prod,db:hiive} > 0.85"

  message = <<EOT
PostgreSQL connection usage is above 85%.

This can cascade into DBConnection queue drops and 500s.
Check app pool sizes, pod count, RDS max_connections, idle connections, and slow transactions.

${var.datadog_notify}
EOT

  priority = 1
  tags     = concat(local.monitor_tags, ["component:postgres"])

  notify_no_data    = true
  no_data_timeframe = 20
  renotify_interval = 30
}

resource "datadog_monitor" "eks_pod_restarts" {
  count = var.enable_datadog_monitors ? 1 : 0

  name = "HIGH: monolith pods restarting"
  type = "query alert"

  query = "sum(last_10m):sum:kubernetes.containers.restarts{env:prod,kube_deployment:hiive-monolith}.as_count() > 2"

  message = <<EOT
Monolith pods are restarting.

Check CrashLoopBackOff, OOMKilled, deployment rollout, node pressure, and dependency failures.

${var.datadog_notify}
EOT

  priority = 2
  tags     = concat(local.monitor_tags, ["component:kubernetes"])

  notify_no_data = false
}
