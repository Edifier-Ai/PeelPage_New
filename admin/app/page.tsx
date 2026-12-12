import { redirect } from "next/navigation";
import { requireAdminSession } from "@/lib/auth";

export default async function Home() {
  await requireAdminSession();
  redirect("/packs");
}
