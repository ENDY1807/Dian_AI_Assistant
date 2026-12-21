const DEFAULT_BASE_URL = "http://127.0.0.1:8000/api/v1";

export class DianClient {
  private baseUrl: string;
  private token: string | null = localStorage.getItem("dian_access_token");

  constructor(baseUrl = DEFAULT_BASE_URL) {
    this.baseUrl = baseUrl;
  }

  setToken(token: string | null) {
    this.token = token;
    if (token) localStorage.setItem("dian_access_token", token);
    else localStorage.removeItem("dian_access_token");
  }

  hasToken(): boolean {
    return Boolean(this.token);
  }

  async request<T>(path: string, init: RequestInit = {}): Promise<T> {
    const headers: Record<string, string> = {
      "Content-Type": "application/json",
      ...(init.headers as Record<string, string> | undefined),
    };
    if (this.token) headers["Authorization"] = `Bearer ${this.token}`;

    const resp = await fetch(`${this.baseUrl}${path}`, { ...init, headers });
    if (resp.status === 401 && this.token) {
      this.setToken(null);
      delete headers["Authorization"];
      const retry = await fetch(`${this.baseUrl}${path}`, { ...init, headers });
      if (retry.ok) {
        if (retry.status === 204) return undefined as T;
        return (await retry.json()) as T;
      }
    }
    if (!resp.ok) {
      const errBody = await resp.json().catch(() => ({}));
      throw new Error(errBody?.error?.message || errBody?.detail?.message || `HTTP ${resp.status}`);
    }
    if (resp.status === 204) return undefined as T;
    return (await resp.json()) as T;
  }
}

export const dianClient = new DianClient();
