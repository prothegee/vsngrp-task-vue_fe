# Problems and Solutions

> Findings while getting the frontend login to reach the Dashboard, and how each was addressed and validated.

Scope: the `web-sample` frontend (`apps/web-sample`), its login flow and its cross-origin call to the backend.

<br>

## Summary

The frontend code is correct. `SignIn.vue` pre-fills the credentials and posts to the backend as expected. The actual login blocker was on the backend side (the keyv refresh-token key, recorded in the backend `problems_and_solutions.md`). On the frontend side there is one configuration gotcha that can also block login: the cross-origin host name.

<br>

## Login flow (for reference)

- Credentials are pre-filled in `apps/web-sample/views/SignIn.vue`: username `test`, password `test`, OTP `111111`.
- Login posts `{ email, password }` to `POST /api/auth/login`. Because the backend runs with `USE_OTP=TEST`, it replies `{ otp: id }` and the UI switches to the OTP screen.
- The OTP screen posts `{ id, pin }` to `POST /api/auth/otp`. On success it stores the tokens and routes to `/dashboard`.
- The API base url is `VITE_API_URL=http://127.0.0.1:3000` (`apps/web-sample/envs/.env.development`).

<br>

## Problem: login blocked by CORS when opened on localhost instead of 127.0.0.1

### Symptom

Login does nothing or fails in the browser, often with no clear message. The network tab shows the login request blocked by CORS, or the response marked as not readable.

### Root cause

The frontend sends credentialed requests: the fetch client uses `credentials: 'include'` (`VITE_WITH_CREDENTIALS=include` in `envs/.env.development`, applied in `apps/common/plugins/fetch.js`). For a credentialed cross-origin request, the browser requires the response to carry a specific `Access-Control-Allow-Origin` (not `*`) plus `Access-Control-Allow-Credentials: true`.

The backend only allowlists `http://127.0.0.1:8080` (and its https form). The vite dev server binds host `127.0.0.1` port `8080` (`apps/web-sample/vite.config.js`). If the page is opened at `http://localhost:8080`, the browser sends `Origin: http://localhost:8080`, which is not allowlisted. The backend then falls back to `Access-Control-Allow-Origin: *`, and the browser blocks the credentialed response, so login fails.

### Solution

Open the app at `http://127.0.0.1:8080`, matching the allowlisted origin and the vite host. Do not use `localhost:8080`.

Optional, if localhost must also work: add the localhost origins to the backend CORS allowlist in `apps/sample-api/.env.json` (`CORS_OPTIONS.origin`), for example `http://localhost:8080` and `https://localhost:8080`.

### Why this is valid

The mismatch is between the browser `Origin` header and the server allowlist. Using the exact allowlisted host makes the server return the specific origin plus credentials true, which is what a credentialed request needs. Widening the allowlist is the alternative when more hosts are required, and it is a server-side config change, not a frontend change.

### How to validate

Compare the CORS response header the backend returns for each origin (backend must be running):

```bash
# allowlisted host: specific origin + credentials
curl -s -i -X POST http://127.0.0.1:3000/api/auth/login \
  -H 'Content-Type: application/json' -H 'Origin: http://127.0.0.1:8080' \
  -d '{"email":"test","password":"test"}' | grep -i '^access-control-allow-'

# non-allowlisted host: falls back to * (a credentialed request rejects this)
curl -s -i -X POST http://127.0.0.1:3000/api/auth/login \
  -H 'Content-Type: application/json' -H 'Origin: http://localhost:8080' \
  -d '{"email":"test","password":"test"}' | grep -i '^access-control-allow-origin'
```

Expected: the 127.0.0.1 origin returns `Access-Control-Allow-Origin: http://127.0.0.1:8080` with `Access-Control-Allow-Credentials: true`, and the localhost origin returns `Access-Control-Allow-Origin: *`. Observed: exactly this.

<br>

## Verification: login reaches the Dashboard end to end

Method: drove the real app in a headless browser (Playwright chromium, which vue_fe already depends on), with the database container and backend running.

Steps and result:
1. Open `http://127.0.0.1:8080/`, it redirects to the signin page.
2. Click Login (username and password pre-filled `test` / `test`), the OTP screen appears.
3. Click OTP (pin pre-filled `111111`), the app routes to `/dashboard` and stays there, not bounced back to signin.
4. The Dashboard renders: the sidebar menu (Demo, T4t, Visuals, Data Entry, and so on) and the summary cards (Feedback, Idle, Active Users, Account Balance).

Observed verdict: `FRONTEND LOGIN E2E PASS`, final url `http://127.0.0.1:8080/dashboard`.

Note: the Dashboard pulls fonts from an external Google Fonts host. When online they load normally (HTTP 200, seen in the network panel). When offline a benign console error can appear (`Failed to load resource: net::ERR_CONNECTION_CLOSED`). Either way it does not affect login or the Dashboard.

<br>

## Problem: login blocked by CORS when the frontend drifts to port 8081

### Symptom

Login fails with `TypeError: NetworkError when attempting to fetch resource`. The console shows `OPTIONS /api/auth/login` as `CORS Missing Allow Origin` with status 204, and the address bar shows the app on `http://127.0.0.1:8081` instead of `8080`.

### Root cause

`apps/web-sample/vite.config.js` sets `port: 8080` but not `strictPort`. When 8080 is already in use (a second frontend instance, or a leftover process), Vite silently falls back to the next free port, 8081. The page origin becomes `http://127.0.0.1:8081`, which the backend does not allowlist (`CORS_OPTIONS.origin` in `apps/sample-api/.env.json` is 8080 only). Because the frontend sends credentialed requests, the browser blocks the response and login fails. Per the README, 8081 is the second sample app (`npm run sample2`, `web-sample2`), and the SAML/OIDC config also targets 8081 for Keycloak, so it is a different origin and is not allowlisted for this app.

Port map: 3000 is the Express API, 8080 is this frontend (`web-sample`), 8081 is the second sample app (`web-sample2`) and also the SAML/Keycloak reference. None of these are marked fixed in the repo docs, they are defaults. Changing the frontend port is allowed, but the backend allowlist must be changed to match, otherwise login breaks.

### Solution

Run the frontend on 8080. If Vite landed on 8081 because 8080 was busy, stop the process holding 8080, then restart the frontend:

```bash
ss -ltnp | rg ':8080 '   # find the stale holder
kill <pid>               # stop it (confirm it is a stale vite or node first)
./debug-fe.sh            # restart, now binds 8080
```

Then open `http://127.0.0.1:8080`. Optional hardening: set `strictPort: true` in `apps/web-sample/vite.config.js` so Vite errors with a clear port-in-use message instead of silently drifting to 8081.

### Why this is valid

Same CORS origin mismatch as the localhost gotcha above, only the port differs. The browser `Origin` (8081) is not allowlisted. Restoring the configured 8080 origin makes the backend return the specific allow-origin plus credentials true, which the credentialed request needs. The "Force Login" checkbox is unrelated: it re-logs an existing session and does not affect CORS.

### How to validate

```bash
# the frontend must be on 8080, not 8081
ss -ltnp | rg ':808[01] '

# from 8081 the preflight is not allowed (no allow-origin), backend running
curl -s -D - -o /dev/null -X OPTIONS http://127.0.0.1:3000/api/auth/login \
  -H 'Origin: http://127.0.0.1:8081' -H 'Access-Control-Request-Method: POST' \
  | grep -i 'access-control-allow-origin' || echo 'blocked as expected'

# from 8080 the preflight is allowed
curl -s -D - -o /dev/null -X OPTIONS http://127.0.0.1:3000/api/auth/login \
  -H 'Origin: http://127.0.0.1:8080' -H 'Access-Control-Request-Method: POST' \
  | grep -i 'access-control-allow'
```

Expected: 8081 returns no allow-origin, 8080 returns `Access-Control-Allow-Origin: http://127.0.0.1:8080` with credentials true. Observed: exactly this.

<br>

## Note

No frontend code change was required. The credentials are correct (`test` / `test` / `111111`) and the login flow is wired correctly. The login failure was the backend keyv bug. The two frontend-facing gotchas to keep in mind when demoing: open on `127.0.0.1:8080` (not localhost), and make sure Vite actually bound 8080 (not 8081).

<br>

---

###### end of problems and solutions
