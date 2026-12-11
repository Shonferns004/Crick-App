# ActiScore admin (React + Vite)

React 18 single-page panel. The Express backend serves the production build at
**http://localhost:4000/admin**.

## Run

```powershell
cd admin
npm install
npm run dev      # http://localhost:5173 — proxies /api to :4000
```

Production build (what the backend serves):

```powershell
npm run build    # writes admin/dist
```

Rebuild after changing anything in `src/`.

## Sign in

- API base: `http://localhost:4000` (pre-filled)
- Admin key: `admin123` (`ADMIN_KEY` in `backend/.env`)

## Features

| Tab | Actions |
| --- | --- |
| Overview | users, teams, matches, live matches, posts, tickers, orders, revenue, quick jumps |
| Posts | hide / unhide / delete community and looking-for posts |
| Tickers | create scrolling lines (news / score / promo), turn on/off, delete |
| Overlays | import ZIP packages, preview graphics, copy OBS URLs; configure the built-in scorebar + ticker |
| Scoring | live scoring console: runs, extras, wickets, undo, output links |
| Discovery | recommendation impressions, CTR, follow conversion, top accounts |
| Badges | badge rules and medals, MVP weights, recalculation |
| Matches | live score, change status (setup / live / completed / abandoned) |
| Users | list with role and join date |
| Orders | store orders with totals |

The old standalone `/overlay/setup.html` page now redirects into the panel at
**Overlays → Built-in scorebar**.

The key lives in `localStorage` and is sent as `X-Admin-Key`.

## Structure

```
src/
  main.jsx      React root
  App.jsx       shell, login, overview, posts, tickers, matches, users, orders
  Overlays.jsx  ZIP overlay desk + built-in scorebar setup
  Scoring.jsx   live scoring console
  DiscoveryAnalytics.jsx
  Badges.jsx    achievements + MVP weights
  icons.jsx     authored line icons and brand mark
  api.js        fetch wrapper, session storage
  styles.css    Cricket Motion Studio instrument theme
```
