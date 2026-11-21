import type { Metadata } from "next";
import "./globals.css";

export const metadata: Metadata = {
  title: "PeelPage 运营",
  description: "贴纸、用户资产和经济数值",
};

export default function RootLayout({ children }: { children: React.ReactNode }) {
  return (
    <html lang="zh-Hans">
      <body>{children}</body>
    </html>
  );
}
