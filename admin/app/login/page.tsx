import { login } from "@/app/actions";
import { SubmitButton } from "@/components/FormControls";
import { ADMIN_VERSION } from "@/components/Shell";

function resolveLoginErrorMessage(code: string | undefined): string | null {
  if (!code) return null;
  if (code === "config") {
    return "服务端尚未配置 ADMIN_PASSWORD 环境变量，请先完成配置。";
  }
  if (code === "secret") {
    return "服务端尚未配置独立的 ADMIN_SESSION_SECRET 环境变量，请先完成配置。";
  }
  if (code === "rate") {
    return "登录尝试次数过多，请 10 分钟后再试。";
  }
  return "邮箱或密码错误。";
}

export default async function LoginPage({ searchParams }: { searchParams: Promise<{ error?: string }> }) {
  const params = await searchParams;
  const errorMessage = resolveLoginErrorMessage(params.error);

  return (
    <main className="flex min-h-screen items-center justify-center bg-canvas px-6">
      <div className="w-full max-w-sm">
        <div className="mb-6 flex items-center gap-2.5">
          {/* eslint-disable-next-line @next/next/no-img-element */}
          <img src="/icon.png" alt="" className="h-9 w-9 rounded-xl" />
          <h1 className="text-xl font-semibold">PeelPage 运营后台</h1>
          <span className="text-xs text-faint">v{ADMIN_VERSION}</span>
        </div>
        <form action={login} className="space-y-4 rounded-2xl border border-line bg-surface p-6 shadow-sm">
          {errorMessage ? (
            <p role="alert" className="rounded-xl border border-coral bg-coral/10 px-3.5 py-2.5 text-sm text-ink">
              {errorMessage}
            </p>
          ) : null}
          <label className="field">
            <span className="field-label">管理员邮箱</span>
            <input name="email" type="email" autoComplete="username" required defaultValue="admin@peelpage.app" />
          </label>
          <label className="field">
            <span className="field-label">登录密码</span>
            <input name="password" type="password" autoComplete="current-password" required autoFocus />
          </label>
          <SubmitButton pendingText="验证中…">登录</SubmitButton>
        </form>
      </div>
    </main>
  );
}
