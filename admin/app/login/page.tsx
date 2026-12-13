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

export default async function LoginPage({
  searchParams,
}: {
  searchParams: Promise<{ error?: string }>;
}) {
  const params = await searchParams;
  const errorMessage = resolveLoginErrorMessage(params.error);

  return (
    <main className="mx-auto flex min-h-screen max-w-md flex-col justify-center px-6">
      <div className="flex items-baseline justify-between gap-3">
        <h1 className="text-3xl font-semibold">PeelPage 运营后台</h1>
        <span className="rounded-full border border-line bg-surface px-2.5 py-0.5 text-xs font-medium text-mute">
          v{ADMIN_VERSION}
        </span>
      </div>
      {errorMessage ? (
        <p role="alert" className="mt-4 rounded-card border border-coral bg-coral/10 px-4 py-3 text-sm text-ink">
          {errorMessage}
        </p>
      ) : null}
      <form action={login} className="mt-6 space-y-3 rounded-card border border-line bg-surface p-5">
        <label className="block text-sm">
          管理员邮箱
          <input
            className="mt-1"
            name="email"
            type="email"
            autoComplete="username"
            required
            defaultValue="admin@peelpage.app"
          />
        </label>
        <label className="block text-sm">
          登录密码
          <input
            className="mt-1"
            name="password"
            type="password"
            autoComplete="current-password"
            required
          />
        </label>
        <SubmitButton pendingText="验证中...">进入后台</SubmitButton>
      </form>
    </main>
  );
}
