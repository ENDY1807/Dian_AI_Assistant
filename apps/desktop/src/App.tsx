import React, { useEffect, useRef, useState } from "react";
import {
  Activity,
  Bell,
  Bot,
  Brain,
  CheckSquare,
  Cpu,
  Globe,
  Home,
  KeyRound,
  LayoutDashboard,
  MessageSquare,
  Mic,
  Monitor,
  Phone,
  PhoneOff,
  Plug,
  Power,
  RotateCcw,
  Settings,
  ShieldAlert,
  Sliders,
  Moon,
  Zap,
} from "lucide-react";
import { dianClient } from "./api/client";

type PageId =
  | "dashboard"
  | "chat"
  | "voice"
  | "memory"
  | "agents"
  | "automation"
  | "notifications"
  | "pc_control"
  | "devices"
  | "smart_home"
  | "research"
  | "tasks"
  | "logs"
  | "models"
  | "integrations"
  | "security"
  | "account";

const NAV_ITEMS: { id: PageId; label: string; icon: React.ReactNode }[] = [
  { id: "dashboard", label: "Dashboard", icon: <LayoutDashboard size={15} /> },
  { id: "chat", label: "AI Chat", icon: <MessageSquare size={15} /> },
  { id: "voice", label: "Voice Assistant", icon: <Mic size={15} /> },
  { id: "memory", label: "Memory Center", icon: <Brain size={15} /> },
  { id: "agents", label: "Agent Management", icon: <Bot size={15} /> },
  { id: "automation", label: "Automation Center", icon: <Zap size={15} /> },
  { id: "notifications", label: "Notification Center", icon: <Bell size={15} /> },
  { id: "pc_control", label: "PC Control", icon: <Monitor size={15} /> },
  { id: "devices", label: "Device Management", icon: <Cpu size={15} /> },
  { id: "smart_home", label: "Smart Home", icon: <Home size={15} /> },
  { id: "research", label: "Research History", icon: <Globe size={15} /> },
  { id: "tasks", label: "Task Manager", icon: <CheckSquare size={15} /> },
  { id: "logs", label: "Activity Logs", icon: <Activity size={15} /> },
  { id: "models", label: "Model Settings", icon: <Sliders size={15} /> },
  { id: "integrations", label: "Integrations", icon: <Plug size={15} /> },
  { id: "security", label: "Security & Permissions", icon: <KeyRound size={15} /> },
  { id: "account", label: "Account Settings", icon: <Settings size={15} /> },
];

function formatUptime(sec: number | undefined): string {
  if (!sec) return "-";
  const h = Math.floor(sec / 3600);
  const m = Math.floor((sec % 3600) / 60);
  return `${h}h ${m}m`;
}

export function App() {
  const [page, setPage] = useState<PageId>("dashboard");
  const [error, setError] = useState<string | null>(null);
  const [notice, setNotice] = useState<string | null>(null);

  const [status, setStatus] = useState<any>(null);
  const [me, setMe] = useState<any>(null);
  const [pcMetrics, setPcMetrics] = useState<any>(null);
  const [usage, setUsage] = useState<any>(null);
  const [agents, setAgents] = useState<any[]>([]);
  const [devices, setDevices] = useState<any[]>([]);
  const [events, setEvents] = useState<any[]>([]);
  const [notifications, setNotifications] = useState<any[]>([]);
  const [approvals, setApprovals] = useState<any[]>([]);
  const [tasks, setTasks] = useState<any[]>([]);
  const [logs, setLogs] = useState<any[]>([]);
  const [memories, setMemories] = useState<any[]>([]);
  const [providers, setProviders] = useState<any[]>([]);
  const [research, setResearch] = useState<any[]>([]);
  const [smartDevices, setSmartDevices] = useState<any[]>([]);
  const [voiceState, setVoiceState] = useState<any>(null);

  // Interactive form states
  const [chatInput, setChatInput] = useState("");
  const [chatMessages, setChatMessages] = useState<any[]>([]);
  const [chatSending, setChatSending] = useState(false);
  const [convId, setConvId] = useState<string | null>(null);
  const [conversations, setConversations] = useState<any[]>([]);
  const chatEndRef = useRef<HTMLDivElement | null>(null);

  const [newMemLayer, setNewMemLayer] = useState("semantic");
  const [newMemContent, setNewMemContent] = useState("");
  const [newTaskTitle, setNewTaskTitle] = useState("");
  const [newEventType, setNewEventType] = useState("");
  const [researchQuery, setResearchQuery] = useState("");
  const [researchUrl, setResearchUrl] = useState("https://example.com");
  const [policyAgent, setPolicyAgent] = useState("pc_control");
  const [policyScope, setPolicyScope] = useState("pc:command_exec");
  const [policyResult, setPolicyResult] = useState<any>(null);
  const [wolMac, setWolMac] = useState("");
  const [incomingCall, setIncomingCall] = useState<any>(null);

  async function loadAll() {
    try {
      setError(null);
      const [st, meData, pc, usg, ag, dv, ev, nf, ap, tk, lg, mm, pr, rs, sh, vc, convs] =
        await Promise.all([
          dianClient.request<any>("/system/status"),
          dianClient.request<any>("/auth/me"),
          dianClient.request<any>("/pc/metrics"),
          dianClient.request<any>("/models/usage"),
          dianClient.request<any[]>("/agents"),
          dianClient.request<any[]>("/devices"),
          dianClient.request<any[]>("/events"),
          dianClient.request<any[]>("/notifications"),
          dianClient.request<any[]>("/approvals"),
          dianClient.request<any[]>("/tasks"),
          dianClient.request<any[]>("/audit-logs?limit=30"),
          dianClient.request<any[]>("/memory"),
          dianClient.request<any>("/models/providers"),
          dianClient.request<any[]>("/research"),
          dianClient.request<any[]>("/smart-home/devices"),
          dianClient.request<any>("/voice/state"),
          dianClient.request<any[]>("/chat/conversations"),
        ]);
      setStatus(st);
      setMe(meData);
      setPcMetrics(pc);
      if (pc?.mac_address) setWolMac((prev) => prev || pc.mac_address);
      setUsage(usg);
      setAgents(ag);
      setDevices(dv);
      setEvents(ev);
      setNotifications(nf);
      setApprovals(ap);
      setTasks(tk);
      setLogs(lg);
      setMemories(mm);
      setProviders(pr.providers || []);
      setResearch(rs);
      setSmartDevices(sh);
      setVoiceState(vc);
      setConversations(convs);
      const todayTitle = `Session ${new Date().toISOString().slice(0, 10)}`;
      const existing = convs.find((c) => c.title === todayTitle) || convs[0];
      if (existing && !convId) {
        setConvId(existing.id);
        const msgs = await dianClient.request<any[]>(`/chat/conversations/${existing.id}/messages`);
        setChatMessages(msgs);
      }
    } catch (e: any) {
      setError(e.message);
    }
  }

  useEffect(() => {
    void loadAll();
  }, []);

  useEffect(() => {
    const callTimer = setInterval(() => {
      void dianClient.request<any>("/calls/incoming").then(setIncomingCall).catch(() => {});
    }, 3000);
    return () => clearInterval(callTimer);
  }, []);

  useEffect(() => {
    if (page !== "dashboard" && page !== "pc_control") return;
    const timer = setInterval(() => {
      void dianClient.request<any>("/pc/metrics").then(setPcMetrics).catch(() => {});
    }, 3000);
    return () => clearInterval(timer);
  }, [page]);

  useEffect(() => {
    chatEndRef.current?.scrollIntoView({ behavior: "smooth" });
  }, [chatMessages, chatSending]);

  async function toggleEmergencyStop() {
    if (!status) return;
    const updated = await dianClient.request<any>("/system/emergency-stop", {
      method: "POST",
      body: JSON.stringify({ active: !status.emergency_stop, reason: "Desktop Command Center" }),
    });
    setStatus(updated);
  }

  async function handlePower(action: "sleep" | "restart" | "shutdown") {
    const label = action.toUpperCase();
    if (!window.confirm(`Confirm PC ${label}? This will ${action} your Windows host.`)) return;
    try {
      setError(null);
      await dianClient.request("/pc/power", {
        method: "POST",
        body: JSON.stringify({ action, confirmed: true }),
      });
      setNotice(`PC ${action} scheduled.`);
      void loadAll();
    } catch (err: any) {
      setError(err.message);
    }
  }

  async function cancelShutdown() {
    await dianClient.request("/pc/cancel-shutdown", { method: "POST" });
    setNotice("Pending restart/shutdown cancelled.");
  }

  async function sendWakeOnLan() {
    if (!wolMac.trim()) return;
    try {
      setError(null);
      await dianClient.request("/pc/wake", {
        method: "POST",
        body: JSON.stringify({ mac_address: wolMac.trim() }),
      });
      setNotice(`Wake-on-LAN magic packet sent to ${wolMac.trim()}.`);
    } catch (err: any) {
      setError(err.message);
    }
  }

  async function respondIncomingCall(action: "answer" | "decline" | "end") {
    if (!incomingCall) return;
    const res = await dianClient.request<any>(`/calls/${incomingCall.id}/respond`, {
      method: "POST",
      body: JSON.stringify({ action }),
    });
    if (action === "answer") {
      setIncomingCall(res);
      if ("speechSynthesis" in window && res?.message) {
        window.speechSynthesis.cancel();
        const utter = new SpeechSynthesisUtterance(`Halo, ini DIAN AI. ${res.message}`);
        utter.lang = "id-ID";
        window.speechSynthesis.speak(utter);
      }
    } else {
      if ("speechSynthesis" in window) window.speechSynthesis.cancel();
      setIncomingCall(null);
    }
  }

  async function triggerTestCall() {
    const res = await dianClient.request<any>("/calls/outbound", {
      method: "POST",
      body: JSON.stringify({
        message: "Ada informasi penting yang perlu perhatian Anda sekarang.",
        override_quiet_hours: true,
      }),
    });
    setIncomingCall(res);
  }

  async function sendChat() {
    if (!chatInput.trim() || chatSending) return;
    let activeConv = convId;
    const text = chatInput.trim();
    setChatInput("");
    setChatMessages((prev) => [...prev, { role: "user", content: text }]);
    setChatSending(true);
    try {
      if (!activeConv) {
        const todayTitle = `Session ${new Date().toISOString().slice(0, 10)}`;
        const conv = await dianClient.request<any>("/chat/conversations", {
          method: "POST",
          body: JSON.stringify({ title: todayTitle }),
        });
        activeConv = conv.id;
        setConvId(activeConv);
        setConversations((prev) => [conv, ...prev]);
      }
      const reply = await dianClient.request<any>(`/chat/conversations/${activeConv}/messages`, {
        method: "POST",
        body: JSON.stringify({ content: text }),
      });
      setChatMessages((prev) => [...prev, reply]);
      void loadAll();
    } catch (err: any) {
      setChatMessages((prev) => [...prev, { role: "system", content: `Error: ${err.message}` }]);
    } finally {
      setChatSending(false);
    }
  }

  async function addMemory() {
    if (!newMemContent.trim()) return;
    await dianClient.request("/memory", {
      method: "POST",
      body: JSON.stringify({ layer: newMemLayer, content: newMemContent.trim(), importance_score: 0.8 }),
    });
    setNewMemContent("");
    void loadAll();
  }

  async function deleteMemory(id: string) {
    await dianClient.request(`/memory/${id}`, { method: "DELETE" });
    void loadAll();
  }

  async function toggleAgent(slug: string, enabled: boolean) {
    await dianClient.request(`/agents/${slug}`, {
      method: "PATCH",
      body: JSON.stringify({ is_enabled: !enabled }),
    });
    void loadAll();
  }

  async function addTask() {
    if (!newTaskTitle.trim()) return;
    await dianClient.request("/tasks", {
      method: "POST",
      body: JSON.stringify({ title: newTaskTitle.trim(), priority: "normal" }),
    });
    setNewTaskTitle("");
    void loadAll();
  }

  async function completeTask(id: string) {
    await dianClient.request(`/tasks/${id}`, {
      method: "PATCH",
      body: JSON.stringify({ status: "completed" }),
    });
    void loadAll();
  }

  async function triggerEvent() {
    if (!newEventType.trim()) return;
    await dianClient.request("/events", {
      method: "POST",
      body: JSON.stringify({
        source: "desktop_ui",
        event_type: newEventType.trim(),
        priority: "normal",
        relevance_score: 0.7,
      }),
    });
    setNewEventType("");
    void loadAll();
  }

  async function ackNotification(id: string) {
    await dianClient.request(`/notifications/${id}/ack`, { method: "POST" });
    void loadAll();
  }

  async function runResearch() {
    if (!researchQuery.trim() || !researchUrl.trim()) return;
    await dianClient.request("/research", {
      method: "POST",
      body: JSON.stringify({ query: researchQuery.trim(), urls: [researchUrl.trim()] }),
    });
    setResearchQuery("");
    void loadAll();
  }

  async function decideApproval(id: string, decision: "approved" | "rejected") {
    await dianClient.request(`/approvals/${id}/decide`, {
      method: "POST",
      body: JSON.stringify({ decision }),
    });
    void loadAll();
  }

  async function evaluatePolicy() {
    const res = await dianClient.request("/agents/evaluate", {
      method: "POST",
      body: JSON.stringify({ agent_slug: policyAgent, scope: policyScope }),
    });
    setPolicyResult(res);
  }

  async function setVoice(state: "idle" | "listening" | "processing" | "speaking") {
    const res = await dianClient.request<Record<string, any>>("/voice/state", {
      method: "POST",
      body: JSON.stringify({ state }),
    });
    setVoiceState((prev: any) => ({ ...prev, ...res }));
  }

  return (
    <div className="layout">
      <aside className="sidebar">
        <div className="brand row" style={{ gap: 10 }}>
          <img src="/logo.png" alt="Dian AI" width={26} height={26} style={{ borderRadius: 6 }} />
          <span>Dian AI</span>
        </div>
        {NAV_ITEMS.map((item) => (
          <button
            key={item.id}
            className={`nav-btn ${page === item.id ? "active" : ""}`}
            onClick={() => setPage(item.id)}
          >
            {item.icon}
            <span>{item.label}</span>
          </button>
        ))}
      </aside>
      <main className="main">
        <div className="topbar">
          <div>
            <h2 style={{ margin: 0, fontSize: 18 }}>
              {NAV_ITEMS.find((n) => n.id === page)?.label}
            </h2>
            <div className="muted">
              Status: {status?.status ?? "loading"} • Host: {pcMetrics?.hostname ?? "-"} • OS: {pcMetrics?.os ?? "-"}
            </div>
          </div>
          <div className="row">
            <button className="btn" onClick={() => void loadAll()}>Refresh</button>
            <button className="btn btn-danger" onClick={() => void toggleEmergencyStop()}>
              <ShieldAlert size={14} style={{ verticalAlign: "middle", marginRight: 6 }} />
              {status?.emergency_stop ? "Clear Emergency Stop" : "Emergency Stop"}
            </button>
          </div>
        </div>

        {error && <div className="card" style={{ borderColor: "var(--danger)", marginBottom: 14 }}>{error}</div>}
        {notice && <div className="card" style={{ borderColor: "var(--success)", marginBottom: 14 }}>{notice}</div>}

        {incomingCall && (
          <div className="card row" style={{ borderColor: "var(--accent)", justifyContent: "space-between", marginBottom: 14, background: "rgba(56, 189, 248, 0.1)" }}>
            <div className="row">
              <Phone size={18} color="#38bdf8" />
              <div>
                <strong>
                  {incomingCall.status === "ringing"
                    ? "DIAN AI memanggil (Info Penting)..."
                    : "Dalam Panggilan — DIAN AI Berbicara"}
                </strong>
                <div className="muted">
                  {incomingCall.status === "ringing"
                    ? "Angkat panggilan untuk mendengar pesan penting dari DIAN AI."
                    : incomingCall.message}
                </div>
              </div>
            </div>
            <div className="row">
              {incomingCall.status === "ringing" ? (
                <>
                  <button className="btn" onClick={() => void respondIncomingCall("answer")}><Phone size={14} style={{ verticalAlign: "middle", marginRight: 6 }} />Angkat</button>
                  <button className="btn btn-danger" onClick={() => void respondIncomingCall("decline")}><PhoneOff size={14} style={{ verticalAlign: "middle", marginRight: 6 }} />Tolak</button>
                </>
              ) : (
                <button className="btn btn-danger" onClick={() => void respondIncomingCall("end")}><PhoneOff size={14} style={{ verticalAlign: "middle", marginRight: 6 }} />Tutup</button>
              )}
            </div>
          </div>
        )}

        {page === "dashboard" && (
          <div className="col">
            <div className="grid">
              <div className="card"><div className="muted">Operational Status</div><div className="kpi">{status?.status ?? "-"}</div></div>
              <div className="card"><div className="muted">Active Agents</div><div className="kpi">{status ? `${status.enabled_agents}/${status.total_agents}` : "-"}</div></div>
              <div className="card"><div className="muted">Connected Devices</div><div className="kpi">{status?.connected_devices ?? 0}</div></div>
              <div className="card"><div className="muted">AI Requests / Tokens</div><div className="kpi">{usage?.summary?.total_requests ?? 0} / {(usage?.summary?.total_prompt_tokens ?? 0) + (usage?.summary?.total_completion_tokens ?? 0)}</div></div>
            </div>

            <div className="grid">
              <div className="card">
                <div className="muted">PC CPU Usage ({pcMetrics?.cpu_cores_logical ?? 0} cores)</div>
                <div className="kpi">{pcMetrics?.cpu_percent ?? 0}%</div>
                <div className="bar-track"><div className="bar-fill" style={{ width: `${pcMetrics?.cpu_percent ?? 0}%` }} /></div>
              </div>
              <div className="card">
                <div className="muted">PC RAM ({pcMetrics?.ram_used_gb ?? 0} / {pcMetrics?.ram_total_gb ?? 0} GB)</div>
                <div className="kpi">{pcMetrics?.ram_percent ?? 0}%</div>
                <div className="bar-track"><div className="bar-fill" style={{ width: `${pcMetrics?.ram_percent ?? 0}%` }} /></div>
              </div>
              <div className="card">
                <div className="muted">Disk C: ({pcMetrics?.disk_used_gb ?? 0} / {pcMetrics?.disk_total_gb ?? 0} GB)</div>
                <div className="kpi">{pcMetrics?.disk_percent ?? 0}%</div>
                <div className="bar-track"><div className="bar-fill" style={{ width: `${pcMetrics?.disk_percent ?? 0}%` }} /></div>
              </div>
              <div className="card">
                <div className="muted">Uptime & Processes</div>
                <div className="kpi">{formatUptime(pcMetrics?.uptime_seconds)}</div>
                <div className="muted" style={{ marginTop: 6 }}>{pcMetrics?.process_count ?? 0} active processes</div>
              </div>
            </div>

            <div className="card col">
              <div className="row" style={{ justifyContent: "space-between", flexWrap: "wrap" }}>
                <div>
                  <strong>Quick PC Power & Wake-on-LAN</strong>
                  <div className="muted">Host MAC: {pcMetrics?.mac_address ?? "not detected"} • Protected by confirmation & audit logging</div>
                </div>
                <div className="row">
                  <button className="btn" onClick={() => void sendWakeOnLan()}><Power size={14} style={{ verticalAlign: "middle", marginRight: 6 }} />ON (WoL)</button>
                  <button className="btn btn-secondary" onClick={() => void handlePower("sleep")}><Moon size={14} style={{ verticalAlign: "middle", marginRight: 6 }} />Sleep</button>
                  <button className="btn btn-warn" onClick={() => void handlePower("restart")}><RotateCcw size={14} style={{ verticalAlign: "middle", marginRight: 6 }} />Restart</button>
                  <button className="btn btn-danger" onClick={() => void handlePower("shutdown")}><Power size={14} style={{ verticalAlign: "middle", marginRight: 6 }} />Shutdown</button>
                  <button className="btn btn-secondary" onClick={() => void cancelShutdown()}>Cancel</button>
                </div>
              </div>
              <div className="row">
                <input className="input" placeholder="Target MAC (e.g. AA:BB:CC:DD:EE:FF)" value={wolMac} onChange={(e) => setWolMac(e.target.value)} />
                <button className="btn" style={{ whiteSpace: "nowrap" }} onClick={() => void sendWakeOnLan()}>Wake PC (WoL)</button>
              </div>
            </div>

            <div className="card">
              <div className="muted" style={{ marginBottom: 8 }}>Recent AI Usage & Activity</div>
              <table>
                <thead><tr><th>Provider</th><th>Model</th><th>Prompt</th><th>Completion</th><th>Latency</th><th>Status</th></tr></thead>
                <tbody>
                  {(usage?.logs || []).slice(0, 6).map((u: any) => (
                    <tr key={u.id}><td>{u.provider}</td><td>{u.model}</td><td>{u.prompt_tokens}</td><td>{u.completion_tokens}</td><td>{u.latency_ms} ms</td><td>{u.status}</td></tr>
                  ))}
                </tbody>
              </table>
            </div>
          </div>
        )}

        {page === "chat" && (
          <div className="chat-shell">
            {conversations.length > 0 && (
              <div className="row" style={{ padding: "10px 16px", borderBottom: "1px solid var(--panel-border)", overflowX: "auto" }}>
                <span className="muted">Daily History:</span>
                {conversations.slice(0, 7).map((c) => (
                  <button
                    key={c.id}
                    className={`badge ${convId === c.id ? "active" : ""}`}
                    style={{ cursor: "pointer" }}
                    onClick={async () => {
                      setConvId(c.id);
                      const msgs = await dianClient.request<any[]>(`/chat/conversations/${c.id}/messages`);
                      setChatMessages(msgs);
                    }}
                  >
                    {c.title}
                  </button>
                ))}
              </div>
            )}
            <div className="chat-messages">
              {chatMessages.length === 0 && (
                <div className="muted" style={{ margin: "auto", textAlign: "center" }}>
                  Start a conversation with DIAN AI. Press Enter to send.
                </div>
              )}
              {chatMessages.map((m, i) => (
                <div key={i} className={`chat-bubble ${m.role}`}>
                  <div className="chat-meta">
                    <span>{m.role === "user" ? "You" : m.role === "assistant" ? "DIAN AI" : "System"}</span>
                    {m.model && <span>• {m.model}</span>}
                  </div>
                  <div>{m.content}</div>
                </div>
              ))}
              {chatSending && (
                <div className="chat-bubble assistant">
                  <div className="chat-meta"><span>DIAN AI</span></div>
                  <div className="muted">Thinking...</div>
                </div>
              )}
              <div ref={chatEndRef} />
            </div>
            <div className="chat-input-bar">
              <input
                className="input"
                placeholder="Message DIAN AI..."
                value={chatInput}
                onChange={(e) => setChatInput(e.target.value)}
                onKeyDown={(e) => {
                  if (e.key === "Enter" && !e.shiftKey) {
                    e.preventDefault();
                    void sendChat();
                  }
                }}
              />
              <button className="btn" disabled={chatSending} onClick={() => void sendChat()}>
                {chatSending ? "Sending..." : "Send"}
              </button>
            </div>
          </div>
        )}

        {page === "pc_control" && (
          <div className="col">
            <div className="grid">
              <div className="card"><div className="muted">Host & OS</div><div className="kpi" style={{ fontSize: 18 }}>{pcMetrics?.hostname}</div><div className="muted">{pcMetrics?.os} ({pcMetrics?.architecture})</div></div>
              <div className="card"><div className="muted">CPU</div><div className="kpi">{pcMetrics?.cpu_percent}%</div><div className="muted">{pcMetrics?.cpu_cores_physical} physical / {pcMetrics?.cpu_cores_logical} logical</div></div>
              <div className="card"><div className="muted">Memory</div><div className="kpi">{pcMetrics?.ram_used_gb} / {pcMetrics?.ram_total_gb} GB</div><div className="muted">{pcMetrics?.ram_percent}% used</div></div>
              <div className="card"><div className="muted">Battery</div><div className="kpi">{pcMetrics?.battery_percent !== null ? `${pcMetrics?.battery_percent}%` : "AC / Desktop"}</div></div>
            </div>
            <div className="card row">
              <button className="btn" onClick={() => void handlePower("sleep")}><Moon size={14} style={{ verticalAlign: "middle", marginRight: 6 }} />Sleep PC</button>
              <button className="btn btn-warn" onClick={() => void handlePower("restart")}><RotateCcw size={14} style={{ verticalAlign: "middle", marginRight: 6 }} />Restart PC</button>
              <button className="btn btn-danger" onClick={() => void handlePower("shutdown")}><Power size={14} style={{ verticalAlign: "middle", marginRight: 6 }} />Shutdown PC</button>
              <button className="btn" onClick={() => void cancelShutdown()}>Cancel Pending Shutdown</button>
            </div>
          </div>
        )}

        {page === "voice" && (
          <div className="card col">
            <div>Current Voice State: <span className="badge">{voiceState?.state ?? "idle"}</span></div>
            <div className="muted">Wake Word: {voiceState?.profile?.wake_word} • Voice: {voiceState?.profile?.voice_name}</div>
            <div className="row">
              {(["idle", "listening", "processing", "speaking"] as const).map((st) => (
                <button key={st} className="btn" onClick={() => void setVoice(st)}>{st}</button>
              ))}
            </div>
          </div>
        )}

        {page === "memory" && (
          <div className="col">
            <div className="card row">
              <select className="input" style={{ width: 160 }} value={newMemLayer} onChange={(e) => setNewMemLayer(e.target.value)}>
                <option value="working">working</option>
                <option value="episodic">episodic</option>
                <option value="semantic">semantic</option>
                <option value="preference">preference</option>
                <option value="task">task</option>
              </select>
              <input className="input" placeholder="Add memory note..." value={newMemContent} onChange={(e) => setNewMemContent(e.target.value)} />
              <button className="btn" onClick={() => void addMemory()}>Save</button>
            </div>
            <div className="card">
              <table>
                <thead><tr><th>Layer</th><th>Content</th><th>Importance</th><th>Action</th></tr></thead>
                <tbody>{memories.map((m) => <tr key={m.id}><td><span className="badge">{m.layer}</span></td><td>{m.content}</td><td>{m.importance_score}</td><td><button className="btn btn-danger" onClick={() => void deleteMemory(m.id)}>Delete</button></td></tr>)}</tbody>
              </table>
            </div>
          </div>
        )}

        {page === "agents" && (
          <div className="card">
            <table>
              <thead><tr><th>Agent</th><th>Risk Tier</th><th>Status</th><th>Allowed Scopes</th><th>Toggle</th></tr></thead>
              <tbody>
                {agents.map((a) => (
                  <tr key={a.id}>
                    <td>{a.name}</td>
                    <td><span className="badge">{a.risk_tier}</span></td>
                    <td>{a.is_enabled ? "Enabled" : "Disabled"}</td>
                    <td>{(a.allowed_scopes || []).join(", ")}</td>
                    <td><button className="btn" onClick={() => void toggleAgent(a.slug, a.is_enabled)}>{a.is_enabled ? "Disable" : "Enable"}</button></td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        )}

        {page === "automation" && (
          <div className="col">
            <div className="card row">
              <input className="input" placeholder="Trigger event type (e.g. pc_idle_check)..." value={newEventType} onChange={(e) => setNewEventType(e.target.value)} />
              <button className="btn" onClick={() => void triggerEvent()}>Ingest Event</button>
            </div>
            <div className="card">
              <table>
                <thead><tr><th>Source</th><th>Event Type</th><th>Priority</th><th>Created</th></tr></thead>
                <tbody>{events.map((ev) => <tr key={ev.id}><td>{ev.source}</td><td>{ev.event_type}</td><td>{ev.priority}</td><td>{ev.created_at}</td></tr>)}</tbody>
              </table>
            </div>
          </div>
        )}

        {page === "notifications" && (
          <div className="col">
            <div className="card row" style={{ justifyContent: "space-between" }}>
              <div>
                <strong>Proactive Notifications & In-App AI Call</strong>
                <div className="muted">Urgent alerts trigger an in-app phone call you can answer or decline</div>
              </div>
              <button className="btn" onClick={() => void triggerTestCall()}><Phone size={14} style={{ verticalAlign: "middle", marginRight: 6 }} />Test AI Call</button>
            </div>
            <div className="card">
              <table>
                <thead><tr><th>Category</th><th>Title</th><th>Delivery</th><th>Action</th></tr></thead>
                <tbody>
                  {notifications.map((n) => (
                    <tr key={n.id}>
                      <td>{n.category}</td><td>{n.title}</td><td>{n.delivery_status}</td>
                      <td>{n.acknowledged_at ? "Acked" : <button className="btn" onClick={() => void ackNotification(n.id)}>Acknowledge</button>}</td>
                    </tr>
                  ))}
                </tbody>
              </table>
            </div>
          </div>
        )}

        {page === "devices" && (
          <div className="card">
            <table>
              <thead><tr><th>Name</th><th>Type</th><th>Platform</th><th>Status</th><th>Trust</th></tr></thead>
              <tbody>{devices.map((d) => <tr key={d.id}><td>{d.name}</td><td>{d.device_type}</td><td>{d.platform}</td><td>{d.status}</td><td>{d.trust_level}</td></tr>)}</tbody>
            </table>
          </div>
        )}

        {page === "smart_home" && (
          <div className="card">
            <table>
              <thead><tr><th>Entity</th><th>Name</th><th>Domain</th><th>State</th></tr></thead>
              <tbody>{smartDevices.map((s) => <tr key={s.id}><td>{s.ha_entity_id}</td><td>{s.friendly_name}</td><td>{s.domain}</td><td>{s.state}</td></tr>)}</tbody>
            </table>
          </div>
        )}

        {page === "research" && (
          <div className="col">
            <div className="card row">
              <input className="input" placeholder="Research query..." value={researchQuery} onChange={(e) => setResearchQuery(e.target.value)} />
              <input className="input" placeholder="Source URL..." value={researchUrl} onChange={(e) => setResearchUrl(e.target.value)} />
              <button className="btn" onClick={() => void runResearch()}>Run Research</button>
            </div>
            <div className="card">
              <table>
                <thead><tr><th>Query</th><th>Summary</th><th>Created</th></tr></thead>
                <tbody>{research.map((r) => <tr key={r.id}><td>{r.query}</td><td>{r.summary}</td><td>{r.created_at}</td></tr>)}</tbody>
              </table>
            </div>
          </div>
        )}

        {page === "tasks" && (
          <div className="col">
            <div className="card row">
              <input className="input" placeholder="New task title..." value={newTaskTitle} onChange={(e) => setNewTaskTitle(e.target.value)} />
              <button className="btn" onClick={() => void addTask()}>Add Task</button>
            </div>
            <div className="card">
              <table>
                <thead><tr><th>Title</th><th>Priority</th><th>Status</th><th>Action</th></tr></thead>
                <tbody>
                  {tasks.map((t) => (
                    <tr key={t.id}>
                      <td>{t.title}</td><td>{t.priority}</td><td>{t.status}</td>
                      <td>{t.status !== "completed" && <button className="btn" onClick={() => void completeTask(t.id)}>Complete</button>}</td>
                    </tr>
                  ))}
                </tbody>
              </table>
            </div>
          </div>
        )}

        {page === "logs" && (
          <div className="card">
            <table>
              <thead><tr><th>Action</th><th>Agent</th><th>Outcome</th><th>Resource</th><th>Time</th></tr></thead>
              <tbody>{logs.map((l) => <tr key={l.id}><td>{l.action}</td><td>{l.agent_slug ?? "-"}</td><td>{l.outcome}</td><td>{l.resource ?? "-"}</td><td>{l.created_at}</td></tr>)}</tbody>
            </table>
          </div>
        )}

        {page === "models" && (
          <div className="col">
            <div className="grid">
              <div className="card"><div className="muted">Total AI Requests</div><div className="kpi">{usage?.summary?.total_requests ?? 0}</div></div>
              <div className="card"><div className="muted">Prompt Tokens</div><div className="kpi">{usage?.summary?.total_prompt_tokens ?? 0}</div></div>
              <div className="card"><div className="muted">Completion Tokens</div><div className="kpi">{usage?.summary?.total_completion_tokens ?? 0}</div></div>
              <div className="card"><div className="muted">Estimated Cost</div><div className="kpi">${usage?.summary?.total_estimated_cost_usd ?? 0}</div></div>
            </div>
            <div className="card">
              <table>
                <thead><tr><th>Provider</th><th>Status</th><th>Default Model</th><th>Discovered Models</th></tr></thead>
                <tbody>{providers.map((p) => <tr key={p.provider}><td>{p.provider}</td><td>{p.status}</td><td>{p.default_model}</td><td>{(p.available_models || []).length}</td></tr>)}</tbody>
              </table>
            </div>
          </div>
        )}

        {page === "integrations" && (
          <div className="grid">
            {providers.map((p) => (
              <div className="card" key={p.provider}>
                <div className="muted">AI Provider</div>
                <div className="kpi" style={{ fontSize: 18 }}>{p.provider.toUpperCase()}</div>
                <div className="muted">Status: {p.status} • Default: {p.default_model}</div>
              </div>
            ))}
            <div className="card"><div className="muted">Smart Home</div><div className="kpi" style={{ fontSize: 18 }}>Home Assistant</div><div className="muted">Entities synced: {smartDevices.length}</div></div>
            <div className="card"><div className="muted">Database</div><div className="kpi" style={{ fontSize: 18 }}>SQLite / Supabase</div><div className="muted">5-Layer Memory & Audit Logs</div></div>
          </div>
        )}

        {page === "security" && (
          <div className="col">
            <div className="card col">
              <strong>Policy Dry-Run Evaluator</strong>
              <div className="row">
                <input className="input" value={policyAgent} onChange={(e) => setPolicyAgent(e.target.value)} placeholder="agent_slug" />
                <input className="input" value={policyScope} onChange={(e) => setPolicyScope(e.target.value)} placeholder="scope" />
                <button className="btn" onClick={() => void evaluatePolicy()}>Evaluate</button>
              </div>
              {policyResult && <div className="muted">Decision: <strong>{policyResult.decision}</strong> — {policyResult.reason}</div>}
            </div>
            <div className="card">
              <div className="muted" style={{ marginBottom: 8 }}>Pending Approvals ({approvals.filter((a) => a.status === "pending").length})</div>
              <table>
                <thead><tr><th>Agent</th><th>Action</th><th>Risk</th><th>Status</th><th>Decision</th></tr></thead>
                <tbody>
                  {approvals.map((a) => (
                    <tr key={a.id}>
                      <td>{a.agent_slug}</td><td>{a.action}</td><td>{a.risk_level}</td><td>{a.status}</td>
                      <td className="row">
                        {a.status === "pending" && (
                          <>
                            <button className="btn" onClick={() => void decideApproval(a.id, "approved")}>Approve</button>
                            <button className="btn btn-danger" onClick={() => void decideApproval(a.id, "rejected")}>Reject</button>
                          </>
                        )}
                      </td>
                    </tr>
                  ))}
                </tbody>
              </table>
            </div>
          </div>
        )}

        {page === "account" && (
          <div className="card col">
            <div><strong>Active Owner Profile</strong></div>
            <div className="muted">Username: {me?.user?.username} • Email: {me?.user?.email} • Role: {me?.user?.role}</div>
            <div className="muted">Active Device: {me?.device?.name} ({me?.device?.platform}) • Trust: {me?.device?.trust_level}</div>
          </div>
        )}
      </main>
    </div>
  );
}
