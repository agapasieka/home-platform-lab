# Remote access & security

How the lab box is reached from outside the house, and how it's protected. Everything here is
free.

**Principle:** the lab is **not exposed to the internet**. It's reached privately from my own
devices; only the odd thing that genuinely needs a public URL gets one, and only behind a login.

```
laptop / phone ──(Tailscale, WireGuard)──► lab box      ← day-to-day: SSH, kubectl, Argo CD, Grafana
visitor ──► Cloudflare edge ──(Access login)──► cloudflared tunnel ──► one service   ← rare: demos
router: no port forwards, UPnP off
```

## 1. Private access — Tailscale

A private WireGuard mesh between my devices and the lab box. The router stays closed, it works
behind CGNAT, and nothing on the box is visible from the internet.

- **Plan:** Personal, free forever for non-commercial use: up to 6 users, unlimited user
  devices, 3 ACL groups, 50 tagged resources (checked Nov 2026). Tag the lab box (`tag:lab`)
  so it isn't tied to whoever logged it in.
- **Use it for:** SSH (or Tailscale SSH), `kubectl`, the Argo CD and Grafana UIs. MagicDNS gives
  `lab` instead of an IP. ACLs limit which device can reach what.
- **Self-hosted alternative:** [Headscale](https://github.com/juanfont/headscale) (open-source
  control server). Needs a public box to run on, e.g. an Oracle Cloud Always Free VM.

### kubectl from outside

kind binds each cluster's API server to `127.0.0.1` by default (`networking.apiServerAddress`) —
**keep it that way.** To use `kubectl` from a laptop, either SSH to the box over Tailscale and run
it there, or tunnel the API port:

```
ssh -L 6443:127.0.0.1:<kind-api-port> lab
```

Only if needed: set `apiServerAddress` to the box's Tailscale IP (`100.x.y.z`), never `0.0.0.0`.

## 2. Public access (rare) — Cloudflare Tunnel + Cloudflare Access

For something that really needs a public URL (showing a demo to someone).

- **Tunnel:** `cloudflared` on the box makes an **outbound-only** connection to Cloudflare. No
  inbound ports, home IP stays hidden. Free on all plans.
- **Access in front — the important part:** visitors must log in (GitHub, Google or a one-time
  email code) before any traffic reaches the box. Cloudflare Zero Trust free plan: up to 50
  users.
- **Needs** a domain on Cloudflare. Use a subdomain of a personal domain; keep the lab **off the
  ContriZone domains** so the business stays clean for a future sale.
- **Lighter option:** Tailscale Funnel gives a public `*.ts.net` URL with no domain, but no login
  in front — only for things that already have their own auth.

### No inbound webhooks needed

Argo CD **pulls** from GitHub (polls every ~3 minutes), so GitOps needs no public webhook endpoint.
Push to the repo and the lab picks it up.

## 3. Hardening the box

- **Router:** no port forwards; UPnP off. If the router supports a guest network / VLAN, put the
  lab on it so a compromised lab can't reach home devices.
- **SSH:** keys only — `PasswordAuthentication no`, `PermitRootLogin no`.
- **Firewall:** `ufw default deny incoming`; allow only on `tailscale0`.
- **⚠ Docker bypasses ufw.** Published container ports are written straight into iptables, so
  `ufw` rules don't apply to them. kind's `extraPortMappings` (used for the Phase 8 ingress)
  default to `listenAddress: "0.0.0.0"` — every interface. Bind to `127.0.0.1` or the Tailscale
  IP instead:

  ```yaml
  nodes:
    - role: control-plane
      extraPortMappings:
        - containerPort: 80
          hostPort: 80
          listenAddress: "100.x.y.z"   # Tailscale IP, not 0.0.0.0
        - containerPort: 443
          hostPort: 443
          listenAddress: "100.x.y.z"
  ```

- **Updates:** `unattended-upgrades` for security patches.
- **Kubernetes:** never expose the API server, Argo CD, Grafana or Vault publicly. Change the
  default Argo CD admin password (or use GitHub SSO via Dex) and delete the
  `argocd-initial-admin-secret`.
- **Secrets:** never plaintext in Git — Vault + Secrets Store CSI (Phase 7), or SOPS / Sealed
  Secrets for bootstrap values. Add a **gitleaks** CI check (as in ContriZone).
- **Backups:** Git holds the desired state; back up anything stateful (Vault Raft snapshots, PVC
  data).

## Design decision: no WAF on the lab box (for now)

A WAF (Coraza / ModSecurity with the OWASP Core Rule Set, or CrowdSec) filters malicious HTTP
traffic aimed at **public** web apps. In this design nothing on the box is public:

- **Tailscale-only services:** only my devices can reach them, so a WAF has nothing to filter.
- **The rare public service:** goes through Cloudflare, which already filters at its edge (DDoS
  protection and Cloudflare's free managed WAF rules), and **Access** stops unauthenticated
  traffic before it reaches the box — stronger than a WAF, which still lets every request in to
  be inspected.
- **Same box = same blast radius:** a WAF on the box it protects is defence in depth, not a
  perimeter. If the box is compromised, so is the WAF. It also costs RAM the kind clusters need.

**Revisit if** a service is ever exposed publicly *without* Access (e.g. a public demo app). Then
add it at the ingress layer, and treat it as a learning exercise too: Coraza (OWASP CRS) as an
ingress / Gateway API plugin, or CrowdSec with a bouncer. Phase 8 (Ingress) or Phase 10 (Gateway
API) is the natural place.
