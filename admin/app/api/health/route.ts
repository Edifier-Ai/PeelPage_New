export async function GET() {
  return Response.json(
    { ok: true, service: "peelpage-admin" },
    { headers: { "Cache-Control": "no-store" } }
  );
}
