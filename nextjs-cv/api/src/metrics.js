const { Registry, Histogram, Counter } = require("prom-client");
const { randomUUID } = require("node:crypto");
const { trace, SpanStatusCode, SpanKind } = require("@opentelemetry/api");

exports.install = (app) => {
  const registry = new Registry();
  const registers = [registry];
  const requests = new Counter({ name: "portfolio_requests_total", help: "Completed application requests", registers });
  const errors = new Counter({ name: "portfolio_errors_total", help: "Server errors (5xx)", registers });
  const latency = new Histogram({ name: "portfolio_duration_seconds", help: "Application latency", registers,
    buckets: [0.005, 0.025, 0.05, 0.1, 0.25, 0.5, 1, 2.5, 5] });
  app.get("/metrics", async (_, res) => res.set("Content-Type", registry.contentType).send(await registry.metrics()));
  app.use((req, res, next) => {
    const incoming = req.get("x-correlation-id");
    const correlationId = /^[a-f0-9-]{36}$/i.test(incoming || "") ? incoming : randomUUID();
    res.set("x-correlation-id", correlationId);
    if (req.path === "/api/health") return next();
    const span = trace.getActiveSpan();
    span?.setAttribute("correlation.id", correlationId);
    const traceId = span?.spanContext().traceId;
    const stop = latency.startTimer();
    res.once("finish", () => {
      requests.inc();
      if (res.statusCode >= 500) errors.inc();
      console.log(JSON.stringify({ correlationId, traceId, method: req.method,
        route: req.route?.path || "other", status: res.statusCode, seconds: stop() }));
    });
    next();
  });
};

exports.insert = (fn) => trace.getTracer("portfolio").startActiveSpan("INSERT contact_messages",
  { kind: SpanKind.CLIENT, attributes: { "db.system.name": "postgresql" } }, async span => {
    try { return await fn(); }
    catch (err) { span.setStatus({code: SpanStatusCode.ERROR}); throw err; }
    finally { span.end(); }
  });
