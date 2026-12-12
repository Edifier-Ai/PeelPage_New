import { verifyAdminRequest } from "@/lib/auth";
import { detectImageFormat, readUpload, saveUpload } from "@/lib/backend";
import { AdminError } from "@/lib/types";

export async function GET(request: Request) {
  const session = await verifyAdminRequest(request);
  if (!session) {
    return Response.json({ error: "Unauthorized" }, { status: 401 });
  }
  const url = new URL(request.url);
  const name = url.searchParams.get("name")?.trim() || "";
  if (!name) {
    return Response.json({ error: "Missing file name" }, { status: 400 });
  }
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

export async function POST(request: Request) {
  const session = await verifyAdminRequest(request);
  if (!session) {
    return Response.json({ error: "Unauthorized" }, { status: 401 });
  }
  try {
    const formData = await request.formData();
    const packId = String(formData.get("id") || formData.get("packId") || "").trim();
    const file = formData.get("file");
    if (!packId) {
      return Response.json({ error: "Missing pack id" }, { status: 400 });
    }
    if (!(file instanceof File) || file.size === 0) {
      return Response.json({ error: "Missing upload file" }, { status: 400 });
    }
    const bytes = Buffer.from(await file.arrayBuffer());
    await saveUpload(packId, bytes, file.name || "sticker.png");
    return Response.json({ ok: true });
  } catch (error) {
    const message = error instanceof AdminError ? error.message : "Upload failed";
    return Response.json({ error: message }, { status: 400 });
  }
}
