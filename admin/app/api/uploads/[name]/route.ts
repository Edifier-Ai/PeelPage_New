import { verifyAdminRequest } from "@/lib/auth";
import { detectImageFormat, readUpload } from "@/lib/backend";

export async function GET(request: Request, context: { params: Promise<{ name: string }> }) {
  const session = await verifyAdminRequest(request);
  if (!session) {
    return Response.json({ error: "Unauthorized" }, { status: 401 });
  }
  const { name } = await context.params;
  const bytes = readUpload(name);
  if (!bytes) {
    return new Response("missing", { status: 404 });
  }
  const detected = detectImageFormat(bytes);
  const contentType = detected?.mime ?? "application/octet-stream";
  return new Response(new Uint8Array(bytes), {
    headers: {
      "Content-Type": contentType,
      "X-Content-Type-Options": "nosniff",
      "Cache-Control": "private, max-age=3600",
    },
  });
}
