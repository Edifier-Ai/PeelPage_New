import { saveClientOpsConfigAction, savePaywallConfigAction } from "@/app/actions";
import { EntityForm } from "@/components/EntityForm";
import { Shell } from "@/components/Shell";
import { PageHeader } from "@/components/ui";
import { requireAdminSession } from "@/lib/auth";
import { loadClientOpsConfig, loadPaywallConfig } from "@/lib/backend";

export const dynamic = "force-dynamic";

export default async function OpsControlPage() {
  await requireAdminSession();
  const [ops, paywall] = await Promise.all([loadClientOpsConfig(), loadPaywallConfig()]);
  const androidOps = ops.android ?? ops;
  const iosOps = ops.ios ?? ops;

  return (
    <Shell>
      <PageHeader title="远程运维与付费墙" />

      <div className="grid gap-6 xl:grid-cols-[minmax(0,1.2fr)_minmax(0,1fr)]">
        <EntityForm
          mode="page"
          action={saveClientOpsConfigAction}
          submitLabel="保存运维开关"
          successMessage="客户端运维配置已保存"
          className="space-y-4"
        >
          <PlatformAdOpsSection prefix="android" title="Android 广告热控与频控" values={androidOps} />
          <PlatformAdOpsSection prefix="ios" title="iOS 广告热控与频控" values={iosOps} />

          <section className="rounded-2xl border border-line bg-surface">
            <h2 className="border-b border-line px-4 py-3 text-sm font-semibold">最低版本门禁</h2>
            <div className="divide-y divide-line">
              <NumberRow
                name="min_supported_android_version_code"
                label="Android 最低强制版本"
                unit="versionCode"
                min={1}
                max={999999}
                defaultValue={ops.min_supported_android_version_code}
              />
              <NumberRow
                name="min_supported_ios_build"
                label="iOS 最低强制构建号"
                unit="Build"
                min={1}
                max={999999}
                defaultValue={ops.min_supported_ios_build}
              />
            </div>
          </section>

          <section className="rounded-2xl border border-line bg-surface">
            <h2 className="border-b border-line px-4 py-3 text-sm font-semibold">维护模式横幅</h2>
            <div className="divide-y divide-line">
              <ToggleRow name="maintenance_mode" label="开启服务维护提示" defaultChecked={ops.maintenance_mode} />
              <div className="space-y-3 p-4">
                <label className="field">
                  <span className="field-label">英文维护提示（en）</span>
                  <textarea
                    name="maintenance_message_en"
                    rows={2}
                    defaultValue={ops.maintenance_message_i18n.en ?? ""}
                    className="w-full"
                  />
                </label>
                <label className="field">
                  <span className="field-label">中文维护提示（zh）</span>
                  <textarea
                    name="maintenance_message_zh"
                    rows={2}
                    defaultValue={ops.maintenance_message_i18n.zh ?? ""}
                    className="w-full"
                  />
                </label>
              </div>
            </div>
          </section>
        </EntityForm>

        <EntityForm
          mode="page"
          action={savePaywallConfigAction}
          submitLabel="保存付费墙配置"
          successMessage="付费墙配置已保存"
          hotkey={false}
          className="space-y-4"
        >
          <section className="rounded-2xl border border-line bg-surface">
            <h2 className="border-b border-line px-4 py-3 text-sm font-semibold">付费墙展示策略</h2>
            <div className="divide-y divide-line">
              <ToggleRow
                name="show_weekly_option"
                label="主付费墙展示周订阅"
                defaultChecked={paywall.show_weekly_option}
              />
              <ToggleRow
                name="show_lifetime_option"
                label="主付费墙展示永久买断"
                defaultChecked={paywall.show_lifetime_option}
              />
              <label className="flex items-center gap-4 px-4 py-3">
                <span className="min-w-0 flex-1 text-sm font-medium">主推高亮方案</span>
                <select name="highlight_plan" defaultValue={paywall.highlight_plan} className="input-sm !w-36">
                  <option value="annual">年度（annual）</option>
                  <option value="monthly">月度（monthly）</option>
                  <option value="lifetime">永久（lifetime）</option>
                </select>
              </label>
              <NumberRow
                name="default_trial_days"
                label="默认免费试用天数"
                unit="天"
                min={0}
                max={90}
                defaultValue={paywall.default_trial_days}
              />
              <NumberRow
                name="winback_cooldown_days"
                label="首年挽留弹窗冷却"
                unit="天"
                min={1}
                max={365}
                defaultValue={paywall.winback_cooldown_days}
              />
            </div>
          </section>
        </EntityForm>
      </div>
    </Shell>
  );
}

function PlatformAdOpsSection({
  prefix,
  title,
  values,
}: {
  prefix: "android" | "ios";
  title: string;
  values: {
    ads_enabled: boolean;
    splash_ads_enabled: boolean;
    interstitial_ads_enabled: boolean;
    rewarded_ads_enabled: boolean;
    intro_ad_free_sessions: number;
    hot_start_splash_cooldown_seconds: number;
    interstitial_cooldown_seconds: number;
    interstitial_daily_cap: number;
  };
}) {
  return (
    <section className="rounded-2xl border border-line bg-surface">
      <h2 className="border-b border-line px-4 py-3 text-sm font-semibold">{title}</h2>
      <div className="divide-y divide-line">
        <ToggleRow name={`${prefix}_ads_enabled`} label="平台广告总开关" defaultChecked={values.ads_enabled} />
        <ToggleRow name={`${prefix}_splash_ads_enabled`} label="开屏广告（冷/热启动）" defaultChecked={values.splash_ads_enabled} />
        <ToggleRow name={`${prefix}_interstitial_ads_enabled`} label="插屏广告" defaultChecked={values.interstitial_ads_enabled} />
        <ToggleRow name={`${prefix}_rewarded_ads_enabled`} label="激励视频广告" defaultChecked={values.rewarded_ads_enabled} />
        <NumberRow
          name={`${prefix}_intro_ad_free_sessions`}
          label="新用户免全屏广告会话数"
          unit="次（0–20）"
          min={0}
          max={20}
          defaultValue={values.intro_ad_free_sessions}
        />
        <NumberRow
          name={`${prefix}_hot_start_splash_cooldown_seconds`}
          label="热启动开屏冷却"
          unit="秒"
          min={1}
          max={86400}
          defaultValue={values.hot_start_splash_cooldown_seconds}
        />
        <NumberRow
          name={`${prefix}_interstitial_cooldown_seconds`}
          label="插屏全局冷却"
          unit="秒"
          min={1}
          max={86400}
          defaultValue={values.interstitial_cooldown_seconds}
        />
        <NumberRow
          name={`${prefix}_interstitial_daily_cap`}
          label="插屏每日次数上限"
          unit="次（0=禁用）"
          min={0}
          max={200}
          defaultValue={values.interstitial_daily_cap}
        />
      </div>
    </section>
  );
}

function ToggleRow({
  name,
  label,
  defaultChecked,
}: {
  name: string;
  label: string;
  defaultChecked: boolean;
}) {
  return (
    <label className="flex items-center justify-between gap-4 px-4 py-3">
      <span className="text-sm font-medium">{label}</span>
      <input name={name} type="checkbox" defaultChecked={defaultChecked} className="h-4 w-4 accent-lavender" />
    </label>
  );
}

function NumberRow({
  name,
  label,
  unit,
  min,
  max,
  defaultValue,
}: {
  name: string;
  label: string;
  unit: string;
  min: number;
  max: number;
  defaultValue: number;
}) {
  return (
    <label className="flex items-center gap-4 px-4 py-3">
      <span className="min-w-0 flex-1 text-sm font-medium">{label}</span>
      <span className="flex shrink-0 items-center gap-2">
        <input
          name={name}
          type="number"
          min={min}
          max={max}
          step={1}
          required
          defaultValue={defaultValue}
          className="input-sm !w-28 text-right tabular-nums"
        />
        <span className="w-24 text-xs text-mute">{unit}</span>
      </span>
    </label>
  );
}
