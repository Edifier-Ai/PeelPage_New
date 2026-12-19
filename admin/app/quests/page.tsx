import Link from "next/link";
import {
  deleteAchievementAction,
  deleteQuestAction,
  saveAchievementAction,
  saveQuestAction,
  toggleEntityAction,
} from "@/app/actions";
import { Drawer } from "@/components/Drawer";
import { EntityForm } from "@/components/EntityForm";
import { LocaleFields } from "@/components/FormFields";
import { DeleteButton, QuickToggle } from "@/components/RowActions";
import { SearchInput } from "@/components/SearchInput";
import { Shell } from "@/components/Shell";
import {
  EmptyRow,
  Field,
  FilterTabs,
  FormSection,
  LocaleBadge,
  PageHeader,
  PrimaryLink,
  SwitchField,
  TableCard,
} from "@/components/ui";
import { requireAdminSession } from "@/lib/auth";
import { loadAchievements, loadQuests, loadRewardRules } from "@/lib/backend";
import {
  ACHIEVEMENT_METRIC_LABELS,
  ACHIEVEMENT_METRICS,
  displayTitle,
  formatNumber,
  QUEST_TRIGGER_LABELS,
  QUEST_TRIGGER_TYPES,
  type AchievementDef,
  type QuestDef,
  type QuestTriggerType,
} from "@/lib/types";
import { buildHref, matchesQuery, type QueryParams } from "@/lib/url";

export default async function QuestsPage({ searchParams }: { searchParams: Promise<QueryParams> }) {
  await requireAdminSession();
  const params = await searchParams;
  const tab = params.tab === "achievements" ? "achievements" : "quests";
  const query = params.q || "";
  const [quests, achievements, rewardRules] = await Promise.all([loadQuests(), loadAchievements(), loadRewardRules()]);
  const closeHref = buildHref("/quests", params);
  const creating = params.new === "1";

  const questRows = quests.filter((q) => matchesQuery(query, q.id, q.trigger_type, q.title_i18n.zh, q.title_i18n.en));
  const achievementRows = achievements.filter((a) =>
    matchesQuery(query, a.id, a.metric, a.title_i18n.zh, a.title_i18n.en)
  );
  const editingQuest = tab === "quests" && params.edit ? quests.find((q) => q.id === params.edit) : undefined;
  const editingAchievement =
    tab === "achievements" && params.edit ? achievements.find((a) => a.id === params.edit) : undefined;
  const activeQuestFish = quests.filter((q) => q.is_active).reduce((sum, q) => sum + q.reward_fish, 0);

  return (
    <Shell>
      <PageHeader
        title="任务与成就"
        actions={
          <>
            <Link href="/economy" className="btn btn-secondary">
              每日任务奖励上限 {formatNumber(rewardRules.quest?.daily_cap ?? 45)}
            </Link>
            <PrimaryLink href={buildHref("/quests", params, { new: "1" })}>
              {tab === "quests" ? "新增每日任务" : "新增成就"}
            </PrimaryLink>
          </>
        }
      />

      <TableCard
        tabs={
          <FilterTabs
            tabs={[
              {
                key: "quests",
                label: "每日任务",
                count: quests.length,
                href: buildHref("/quests", { q: params.q }),
                active: tab === "quests",
              },
              {
                key: "achievements",
                label: "里程碑成就",
                count: achievements.length,
                href: buildHref("/quests", { q: params.q, tab: "achievements" }),
                active: tab === "achievements",
              },
            ]}
          />
        }
        toolbar={
          <>
            {tab === "quests" ? (
              <p className="text-xs text-mute">
                启用中的任务奖励合计 {formatNumber(activeQuestFish)} 小鱼干 / 日
              </p>
            ) : null}
            <div className="ml-auto w-full sm:w-auto">
              <SearchInput placeholder="搜索名称 / ID" />
            </div>
          </>
        }
      >
        {tab === "quests" ? (
          <table className="data-table min-w-[720px]">
            <thead>
              <tr>
                <th>任务</th>
                <th>触发事件</th>
                <th className="text-right">目标次数</th>
                <th className="text-right">奖励</th>
                <th>语种</th>
                <th>启用</th>
                <th />
              </tr>
            </thead>
            <tbody>
              {questRows.map((q) => {
                const editHref = buildHref("/quests", params, { edit: q.id });
                return (
                  <tr key={q.id} className={`row-link ${editingQuest?.id === q.id ? "row-active" : ""}`}>
                    <td>
                      <Link href={editHref} scroll={false} className="block hover:underline">
                        <span className="font-semibold">{displayTitle(q.title_i18n, q.id)}</span>
                        <span className="mt-0.5 block font-mono text-xs text-mute">{q.id}</span>
                      </Link>
                    </td>
                    <td className="text-mute">{QUEST_TRIGGER_LABELS[q.trigger_type as QuestTriggerType] || q.trigger_type}</td>
                    <td className="text-right tabular-nums">{q.target_count}</td>
                    <td className="text-right tabular-nums">{formatNumber(q.reward_fish)}</td>
                    <td>
                      <LocaleBadge i18n={q.title_i18n} />
                    </td>
                    <td>
                      <QuickToggle action={toggleEntityAction} entity="quest" id={q.id} checked={q.is_active} onLabel="启用" offLabel="停用" />
                    </td>
                    <td className="text-right">
                      <Link href={editHref} scroll={false} className="text-sm font-semibold text-lavender hover:underline">
                        编辑
                      </Link>
                    </td>
                  </tr>
                );
              })}
              {questRows.length === 0 ? <EmptyRow colSpan={7}>没有符合条件的每日任务</EmptyRow> : null}
            </tbody>
          </table>
        ) : (
          <table className="data-table min-w-[720px]">
            <thead>
              <tr>
                <th>成就</th>
                <th>统计维度</th>
                <th className="text-right">达成阈值</th>
                <th className="text-right">奖励</th>
                <th>语种</th>
                <th>启用</th>
                <th />
              </tr>
            </thead>
            <tbody>
              {achievementRows.map((a) => {
                const editHref = buildHref("/quests", params, { edit: a.id });
                return (
                  <tr key={a.id} className={`row-link ${editingAchievement?.id === a.id ? "row-active" : ""}`}>
                    <td>
                      <Link href={editHref} scroll={false} className="block hover:underline">
                        <span className="font-semibold">{displayTitle(a.title_i18n, a.id)}</span>
                        <span className="mt-0.5 block font-mono text-xs text-mute">{a.id}</span>
                      </Link>
                    </td>
                    <td className="text-mute">{ACHIEVEMENT_METRIC_LABELS[a.metric] || a.metric}</td>
                    <td className="text-right tabular-nums">{formatNumber(a.threshold)}</td>
                    <td className="text-right tabular-nums">{formatNumber(a.reward_fish)}</td>
                    <td>
                      <LocaleBadge i18n={a.title_i18n} />
                    </td>
                    <td>
                      <QuickToggle
                        action={toggleEntityAction}
                        entity="achievement"
                        id={a.id}
                        checked={a.is_active}
                        onLabel="启用"
                        offLabel="停用"
                      />
                    </td>
                    <td className="text-right">
                      <Link href={editHref} scroll={false} className="text-sm font-semibold text-lavender hover:underline">
                        编辑
                      </Link>
                    </td>
                  </tr>
                );
              })}
              {achievementRows.length === 0 ? <EmptyRow colSpan={7}>没有符合条件的成就</EmptyRow> : null}
            </tbody>
          </table>
        )}
      </TableCard>

      {tab === "quests" && (editingQuest || creating) ? (
        <Drawer
          title={editingQuest ? displayTitle(editingQuest.title_i18n, editingQuest.id) : "新增每日任务"}
          subtitle={editingQuest?.id}
          closeHref={closeHref}
        >
          <QuestForm key={editingQuest?.id ?? "new"} quest={editingQuest} closeHref={closeHref} />
        </Drawer>
      ) : null}
      {tab === "achievements" && (editingAchievement || creating) ? (
        <Drawer
          title={editingAchievement ? displayTitle(editingAchievement.title_i18n, editingAchievement.id) : "新增成就"}
          subtitle={editingAchievement?.id}
          closeHref={closeHref}
        >
          <AchievementForm key={editingAchievement?.id ?? "new"} achievement={editingAchievement} closeHref={closeHref} />
        </Drawer>
      ) : null}
    </Shell>
  );
}

function QuestForm({ quest, closeHref }: { quest?: QuestDef; closeHref: string }) {
  const isNew = !quest;
  const trigger = quest?.trigger_type ?? "journal_save";
  const knownTrigger = QUEST_TRIGGER_TYPES.includes(trigger as QuestTriggerType);
  return (
    <EntityForm
      mode="drawer"
      action={saveQuestAction}
      submitLabel={isNew ? "创建任务" : "保存"}
      successMessage={isNew ? "任务已创建" : "任务已保存"}
      successHref={closeHref}
      footerStart={
        quest ? (
          <DeleteButton
            action={deleteQuestAction}
            fields={{ id: quest.id }}
            title={`删除每日任务「${displayTitle(quest.title_i18n, quest.id)}」？`}
            message="删除后客户端将不再下发该任务。"
          />
        ) : null
      }
    >
      {isNew ? <input type="hidden" name="is_new" value="1" /> : null}
      <FormSection title="任务规则">
        <div className="grid gap-3 sm:grid-cols-2">
          <Field label="任务 ID" hint={isNew ? "创建后不可修改" : undefined}>
            <input name="id" defaultValue={quest?.id ?? ""} readOnly={!isNew} required placeholder="q_write_today" />
          </Field>
          <Field label="触发事件">
            <select name="trigger_type" defaultValue={trigger} required>
              {!knownTrigger ? <option value={trigger}>未识别（{trigger}）</option> : null}
              {QUEST_TRIGGER_TYPES.map((t) => (
                <option key={t} value={t}>
                  {QUEST_TRIGGER_LABELS[t]}
                </option>
              ))}
            </select>
          </Field>
          <Field label="目标次数">
            <input name="target_count" type="number" min={1} step={1} defaultValue={quest?.target_count ?? 1} required />
          </Field>
          <Field label="奖励小鱼干">
            <input name="reward_fish" type="number" min={0} step={1} defaultValue={quest?.reward_fish ?? 15} required />
          </Field>
        </div>
        <SwitchField name="is_active" label="启用任务" defaultChecked={quest?.is_active ?? true} />
      </FormSection>
      <FormSection title="多语言文案">
        <LocaleFields
          required={isNew ? ["zh", "en"] : []}
          fields={[
            { prefix: "title", label: "标题", values: quest?.title_i18n ?? {}, primary: true },
            { prefix: "desc", label: "说明", values: quest?.description_i18n ?? {}, multiline: true, rows: 2 },
          ]}
        />
      </FormSection>
    </EntityForm>
  );
}

function AchievementForm({ achievement, closeHref }: { achievement?: AchievementDef; closeHref: string }) {
  const isNew = !achievement;
  return (
    <EntityForm
      mode="drawer"
      action={saveAchievementAction}
      submitLabel={isNew ? "创建成就" : "保存"}
      successMessage={isNew ? "成就已创建" : "成就已保存"}
      successHref={closeHref}
      footerStart={
        achievement ? (
          <DeleteButton
            action={deleteAchievementAction}
            fields={{ id: achievement.id }}
            title={`删除成就「${displayTitle(achievement.title_i18n, achievement.id)}」？`}
            message="删除后客户端将不再展示该成就。"
          />
        ) : null
      }
    >
      {isNew ? <input type="hidden" name="is_new" value="1" /> : null}
      <FormSection title="达成规则">
        <div className="grid gap-3 sm:grid-cols-2">
          <Field label="成就 ID" hint={isNew ? "创建后不可修改" : undefined}>
            <input name="id" defaultValue={achievement?.id ?? ""} readOnly={!isNew} required placeholder="first_page" />
          </Field>
          <Field label="统计维度">
            <select name="metric" defaultValue={achievement?.metric ?? "total_entries"} required>
              {ACHIEVEMENT_METRICS.map((m) => (
                <option key={m} value={m}>
                  {ACHIEVEMENT_METRIC_LABELS[m]}
                </option>
              ))}
            </select>
          </Field>
          <Field label="达成阈值">
            <input name="threshold" type="number" min={1} step={1} defaultValue={achievement?.threshold ?? 10} required />
          </Field>
          <Field label="奖励小鱼干">
            <input name="reward_fish" type="number" min={0} step={1} defaultValue={achievement?.reward_fish ?? 50} required />
          </Field>
          <Field label="徽章资源键" className="sm:col-span-2">
            <input name="badge_asset_key" defaultValue={achievement?.badge_asset_key ?? ""} placeholder="stk_ach_first_page" />
          </Field>
        </div>
        <SwitchField name="is_active" label="启用成就" defaultChecked={achievement?.is_active ?? true} />
      </FormSection>
      <FormSection title="多语言文案">
        <LocaleFields
          required={isNew ? ["zh", "en"] : []}
          fields={[
            { prefix: "title", label: "标题", values: achievement?.title_i18n ?? {}, primary: true },
            { prefix: "desc", label: "说明", values: achievement?.description_i18n ?? {}, multiline: true, rows: 2 },
          ]}
        />
      </FormSection>
    </EntityForm>
  );
}
