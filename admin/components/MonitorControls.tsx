"use client";

import { useRouter } from "next/navigation";
import { useState, useTransition } from "react";
import {
  manualVmControlAction,
  overrideBudgetCircuitAction,
  runMonitorCheckNowAction,
  sendMonitorTestAlertAction,
} from "@/app/actions";
import { useFeedback } from "@/components/Feedback";
import type { CircuitState } from "@/lib/monitor-types";

export function MonitorHeaderActions() {
  const router = useRouter();
  const { toast } = useFeedback();
  const [pending, startTransition] = useTransition();

  const runNow = () => {
    startTransition(async () => {
      const fd = new FormData();
      fd.set("_inline", "1");
      fd.set("notify", "0");
      const res = await runMonitorCheckNowAction(fd);
      toast(res.ok ? "success" : "error", res.ok ? res.message || "巡检完成" : res.error);
      router.refresh();
    });
  };

  const sendTest = () => {
    startTransition(async () => {
      const fd = new FormData();
      fd.set("_inline", "1");
      const res = await sendMonitorTestAlertAction(fd);
      toast(res.ok ? "success" : "error", res.ok ? res.message || "已发送测试通知" : res.error);
      router.refresh();
    });
  };

  return (
    <>
      <button type="button" onClick={sendTest} disabled={pending} className="btn btn-secondary">
        {pending ? "执行中…" : "发送测试告警"}
      </button>
      <button type="button" onClick={runNow} disabled={pending} className="btn btn-primary">
        {pending ? "巡检中…" : "立即刷新巡检"}
      </button>
    </>
  );
}

export function CircuitBreakerControls({
  circuitState,
  vmStatus,
  vmName,
}: {
  circuitState: CircuitState;
  vmStatus: string;
  vmName: string;
}) {
  const router = useRouter();
  const { toast, confirm } = useFeedback();
  const [pending, startTransition] = useTransition();
  const [note, setNote] = useState("");

  const handleOverride = async (resumeVm: boolean) => {
    const reason = note.trim() || (resumeVm ? "已核实费用，解除熔断并恢复服务" : "已核实费用，本月手动放行");
    const ok = await confirm({
      title: resumeVm ? "解除熔断并恢复主机？" : "手动解除本月熔断？",
      message: resumeVm
        ? `将取消当前熔断保护并启动 ${vmName}，同时关闭维护横幅。`
        : "本月剩余时间将不再因超预算自动停止主机，需持续关注账单。",
      confirmLabel: resumeVm ? "确认解除并开机" : "确认解除",
    });
    if (!ok) return;
    startTransition(async () => {
      const fd = new FormData();
      fd.set("_inline", "1");
      fd.set("note", reason);
      fd.set("resume_vm", resumeVm ? "1" : "0");
      const res = await overrideBudgetCircuitAction(fd);
      toast(res.ok ? "success" : "error", res.ok ? res.message || "已解除熔断" : res.error);
      if (res.ok) setNote("");
      router.refresh();
    });
  };

  const handleVmAction = async (vmAction: "stop" | "start") => {
    const reason = note.trim() || (vmAction === "stop" ? "紧急止损手动停机" : "恢复线上服务手动开机");
    const ok = await confirm({
      title: vmAction === "stop" ? `立即停止 ${vmName}？` : `启动 ${vmName}？`,
      message:
        vmAction === "stop"
          ? "停机将中断后端 API 与商店验单，但立即阻断计算与公网出站费用，数据库磁盘完整保留。"
          : "将向 GCP 发送开机指令，约 1 分钟后 API 恢复响应。",
      confirmLabel: vmAction === "stop" ? "确认停机" : "确认启动",
      danger: vmAction === "stop",
    });
    if (!ok) return;
    startTransition(async () => {
      const fd = new FormData();
      fd.set("_inline", "1");
      fd.set("vm_action", vmAction);
      fd.set("note", reason);
      const res = await manualVmControlAction(fd);
      toast(res.ok ? "success" : "error", res.ok ? res.message || "指令已发送" : res.error);
      if (res.ok) setNote("");
      router.refresh();
    });
  };

  const isStopped = vmStatus === "TERMINATED" || vmStatus === "STOPPED" || circuitState === "stopped";

  return (
    <div className="mt-4 flex flex-wrap items-center gap-2 border-t border-line pt-4">
      <input
        type="text"
        value={note}
        onChange={(e) => setNote(e.target.value)}
        placeholder="操作备注（解除熔断或启停主机时写入审计日志）"
        className="input-sm min-w-[220px] flex-1"
      />
      {circuitState === "countdown" ? (
        <button type="button" onClick={() => handleOverride(false)} disabled={pending} className="btn btn-primary">
          手动解除本月熔断
        </button>
      ) : null}
      {circuitState === "stopped" ? (
        <button type="button" onClick={() => handleOverride(true)} disabled={pending} className="btn btn-primary">
          解除熔断并恢复开机
        </button>
      ) : null}
      {isStopped ? (
        <button type="button" onClick={() => handleVmAction("start")} disabled={pending} className="btn btn-secondary">
          启动主机
        </button>
      ) : (
        <button type="button" onClick={() => handleVmAction("stop")} disabled={pending} className="btn btn-danger">
          应急停机止损
        </button>
      )}
    </div>
  );
}
