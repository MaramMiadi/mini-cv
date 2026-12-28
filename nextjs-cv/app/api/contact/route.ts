import { NextRequest, NextResponse } from "next/server";
import { context, propagation, trace } from "@opentelemetry/api";


export async function POST(request: NextRequest) {
  let body: unknown;

  try {
    body = await request.json();
  } catch {
    return NextResponse.json(
      {
        error: {
          code: "INVALID_JSON",
          message: "Le corps de la requête contient un JSON invalide.",
        },
      },
      { status: 400 }
    );
  }

  const apiUrl = process.env.API_URL || "http://localhost:4000";
  const correlationId = crypto.randomUUID();
  const span = trace.getActiveSpan();
  span?.setAttribute("correlation.id", correlationId);
  const headers: Record<string, string> = {
    "Content-Type": "application/json",
    "x-correlation-id": correlationId,
  };
  propagation.inject(context.active(), headers);
  console.log(JSON.stringify({ correlationId, traceId: span?.spanContext().traceId, route: "/api/contact" }));

  try {
    const response = await fetch(`${apiUrl}/api/contact`, {
      method: "POST",
      headers,
      body: JSON.stringify(body),
      cache: "no-store",
      signal: AbortSignal.timeout(10000),
    });

    const data: unknown = await response.json();

    return NextResponse.json(data, {
      status: response.status,
      headers: { "x-correlation-id": correlationId },
    });
  } catch {
    return NextResponse.json(
      {
        error: {
          code: "API_UNAVAILABLE",
          message: "Le service de contact est temporairement indisponible.",
        },
      },
      { status: 502, headers: { "x-correlation-id": correlationId } }
    );
  }
}
