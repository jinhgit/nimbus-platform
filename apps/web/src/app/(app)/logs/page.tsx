"use client";

import { Suspense, useEffect, useState } from "react";
import { useRouter, useSearchParams } from "next/navigation";
import { Card, ErrorBanner, Page, PageHeader } from "@/components/ui";
import { fetchServiceLogs, fetchServices, type AppService, type LogSnapshot } from "@/lib/api";

function ServiceLogs({ serviceId }: { serviceId: string }) {
  const [snapshot, setSnapshot] = useState<LogSnapshot | null>(null);
  const [error, setError] = useState<string | null>(null);
  const [revision, setRevision] = useState(0);

  useEffect(() => {
    let active = true;
    fetchServiceLogs(serviceId)
      .then((response) => {
        if (!active) return;
        if (response.success && response.data) setSnapshot(response.data);
        else setError(response.error?.message ?? "로그를 불러오지 못했습니다.");
      })
      .catch(() => { if (active) setError("로그 요청에 실패했습니다."); });
    return () => { active = false; };
  }, [serviceId, revision]);

  return (
    <section className="mt-4" aria-label="서비스 로그">
      <div className="mb-3 flex items-center justify-between gap-3">
        <p className="text-sm text-[var(--muted)]" role="status">
          {snapshot ? `${snapshot.serviceName} · ${snapshot.source}` : error ? "로그 조회 실패" : "로그를 불러오는 중…"}
        </p>
        <button
          className="nimbus-btn-ghost"
          type="button"
          onClick={() => {
            setError(null);
            setSnapshot(null);
            setRevision((value) => value + 1);
          }}
        >
          새로고침
        </button>
      </div>
      {error && <ErrorBanner message={error} />}
      {snapshot && (
        <pre className="max-h-[32rem] overflow-auto whitespace-pre-wrap break-all rounded-lg bg-black/40 p-4 text-xs text-zinc-200">
          {snapshot.lines.map(({ timestamp, level, pod, message }) =>
            `${timestamp} [${level}] ${pod} ${message}`,
          ).join("\n") || "표시할 로그가 없습니다."}
        </pre>
      )}
    </section>
  );
}

function LogsContent() {
  const router = useRouter();
  const requestedId = useSearchParams().get("serviceId");
  const [services, setServices] = useState<AppService[] | null>(null);
  const [error, setError] = useState<string | null>(null);

  useEffect(() => {
    let active = true;
    fetchServices({})
      .then((response) => {
        if (!active) return;
        if (response.success && response.data) setServices(response.data);
        else setError(response.error?.message ?? "서비스를 불러오지 못했습니다.");
      })
      .catch(() => { if (active) setError("서비스 목록 요청에 실패했습니다."); });
    return () => { active = false; };
  }, []);

  if (error) return <ErrorBanner message={error} />;
  if (!services) return <p role="status">서비스를 불러오는 중…</p>;
  if (!services.length) return <p>현재 워크스페이스에 서비스가 없습니다.</p>;

  const serviceId = requestedId ?? services[0].id;
  const selected = services.some((service) => service.id === serviceId);

  return (
    <Card>
      <label className="flex flex-wrap items-center gap-3 text-sm" htmlFor="log-service">
        서비스
        <select
          id="log-service"
          className="rounded-lg border border-[var(--border)] bg-[var(--card)] px-3 py-2"
          value={selected ? serviceId : ""}
          onChange={(event) => router.replace(`/logs?serviceId=${encodeURIComponent(event.target.value)}`)}
        >
          {!selected && <option value="" disabled>서비스 선택</option>}
          {services.map((service) => <option key={service.id} value={service.id}>{service.name}</option>)}
        </select>
      </label>
      {selected ? <ServiceLogs key={serviceId} serviceId={serviceId} /> : <p className="mt-4">현재 워크스페이스의 서비스를 선택하세요.</p>}
    </Card>
  );
}

export default function LogsPage() {
  return (
    <Page>
      <PageHeader title="Logs" description="서비스의 최근 로그 스냅샷을 조회합니다." />
      <Suspense fallback={<p role="status">서비스를 불러오는 중…</p>}>
        <LogsContent />
      </Suspense>
    </Page>
  );
}
