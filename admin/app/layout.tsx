import type { Metadata } from "next";
import { AdminProviders } from "@/components/Feedback";
import "./globals.css";

export const metadata: Metadata = {
  title: "PeelPage 运营后台",
  description: "PeelPage 运营配置与用户资产管理",
};

export default function RootLayout({ children }: { children: React.ReactNode }) {
  return (
    <html lang="zh-Hans">
      <body>
        <AdminProviders>{children}</AdminProviders>
      </body>
    </html>
  );
}
