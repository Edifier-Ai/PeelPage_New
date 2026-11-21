import { login } from "@/app/actions";

export default async function LoginPage({
  searchParams,
}: {
  searchParams: Promise<{ error?: string }>;
}) {
  const params = await searchParams;
  return (
    <main className="mx-auto flex min-h-screen max-w-md flex-col justify-center px-6">
      <h1 className="text-3xl font-semibold">PeelPage 运营</h1>
      <p className="mt-2 text-sm text-mute">日记正文不会出现在这里。</p>
      {params.error ? <p className="mt-4 text-sm text-coral">邮箱或密码不对。</p> : null}
      <form action={login} className="mt-6 space-y-3">
        <label className="block text-sm">
          邮箱
          <input className="mt-1" name="email" type="email" autoComplete="username" required defaultValue="admin@peelpage.app" />
        </label>
        <label className="block text-sm">
          密码
          <input className="mt-1" name="password" type="password" autoComplete="current-password" required />
        </label>
        <button type="submit">进入后台</button>
      </form>
    </main>
  );
}
