# poyocraft.com Static Site (Cloudflare Pages)

Pure static compliance and studio website for **PoyoCraft** and **PeelPage** (`com.peelpage.penguinjournal`). No build step required.

## Routes

- `/` — PoyoCraft studio directory
- `/peelpage/privacy` — PeelPage Privacy Policy (EN / ZH)
- `/peelpage/terms` — PeelPage Terms of Service / EULA (EN / ZH)
- `/peelpage/account-deletion` — Google Play mandatory Account & Data Deletion instructions (EN / ZH)
- `/peelpage/support` — Help & FAQ (EN / ZH)
- `/app-ads.txt` — Authorized digital sellers for AdMob / TopOn verification
- `_redirects` — Convenience redirects (`/privacy`, `/terms`, `/privacyPolicy.html`, `/termsOfService.html`)
- `_headers` — Security headers (CSP, `X-Frame-Options`, `X-Content-Type-Options`, `Referrer-Policy`)

## Deployment on Cloudflare Pages

### Option A: Git Integration (Recommended)

1. In Cloudflare Dashboard, open **Workers & Pages > Create > Pages > Connect to Git**.
2. Select this repository.
3. Configure build settings:
   - **Framework preset**: `None`
   - **Build command**: *(leave empty)*
   - **Build output directory**: `site`
4. After the initial deployment succeeds, open **Custom domains** and add `poyocraft.com` and `www.poyocraft.com`.

### Option B: Direct CLI Deploy

```bash
npx wrangler pages deploy site --project-name=poyocraft-site
```

## Adding Future Apps

Create a new directory such as `site/<app-slug>/privacy/index.html`, `site/<app-slug>/terms/index.html`, and `site/<app-slug>/account-deletion/index.html`, then add an app card to `site/index.html`.
