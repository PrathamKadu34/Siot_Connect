# SIOT CONNECT 2.0 — Navigation Architecture

## 1. Router
`GoRouter` with a top-level `ShellRoute` hosting `AppShell` (adaptive navigation). All feature screens are child routes of the shell except `/splash` and `/login`.

```
/splash            → SplashScreen (session restore, no auth required)
/login             → LoginScreen (redirects to / if authenticated)
/ (ShellRoute)
  ├── /             → DashboardScreen (role-specific content)
  ├── /departments  → DepartmentsScreen        [Phase 3]
  ├── /attendance   → AttendanceScreen         [Phase 4]
  ├── /notices      → NoticesScreen            [Phase 5]
  ├── /assignments  → AssignmentsScreen        [Phase 5]
  ├── /learning     → LearningHubScreen        [Phase 5]
  ├── /map          → CampusMapScreen          [Phase 5]
  ├── /complaints   → ComplaintsScreen         [Phase 5]
  ├── /notifications→ NotificationsScreen     [Phase 6]
  ├── /academic     → AcademicScreen           [Phase 3]
  ├── /certificates → CertificatesScreen       [Phase 6]
  ├── /profile      → ProfileScreen
  ├── /settings     → SettingsScreen
  └── /help         → HelpScreen
```

## 2. Route guards (client-side convenience only; server is authoritative)
`GoRouter.redirect` evaluates in order:
1. No session + location != `/splash`, `/login` → `/login`.
2. Session present + location == `/login` or `/splash` → `/`.
3. Account status != `active` → `/login` with pending/rejected/deactivated message (session is never issued for non-active accounts).
4. `!permissionMatrix.can(role, routePermission)` → `/` with "Access restricted" snackbar.
5. Cross-department route parameter mismatch → stripped/denied.

**Important:** Guards prevent accidental UI navigation; they are not a security boundary. Every API request re-verifies the JWT, role, permission, and department scope on the server.

## 3. Adaptive shell (Material 3)

| Width | Layout | Navigation |
|---|---|---|
| `< 600 dp` (phone) | Full-width content | `NavigationBar` (bottom), 4 primary destinations + "More" menu |
| `600–1024 dp` (tablet) | Content + collapsible rail | `NavigationRail` |
| `>= 1024 dp` (desktop/web) | `NavigationDrawer` (280 dp) + responsive content grid | Persistent drawer with grouped sections, search, profile footer |

Top `AppBar` shows: current title, online/offline connectivity badge, notification bell (Phase 6), theme toggle, profile avatar.

Content is constrained with `ConstrainedBox(maxWidth: 1280)` on wide screens and uses `LayoutBuilder`/`MediaQuery.sizeOf` breakpoints defined in `core/responsive/breakpoints.dart`. No stretched phone layouts on desktop.

## 4. Destination sets by role (Phase 1 foundation set; expanded per phase)

| Role | Primary destinations |
|---|---|
| Admin | Dashboard, Departments*, Attendance*, Complaints*, Notifications*, Settings |
| HOD | Dashboard, Attendance*, Notices*, Assignments*, Complaints*, Settings |
| Staff | Dashboard, Attendance*, Assignments*, Notices*, Settings |
| Student | Dashboard, Attendance*, Assignments*, Learning*, Complaints*, Settings |

`*` denotes the route is reserved in the router and activated in its implementation phase; Phase 1 does not expose dead menu items — currently implemented destinations are Dashboard, Profile, Settings, Help, plus role-appropriate Sign out.

## 5. Deep links & state restoration
- `GoRouter` handles web URLs and desktop deep links.
- Session token restored from `flutter_secure_storage` on `/splash`; validated against the server when online, otherwise cached profile is used read-only with an offline banner.
- On 401 from any endpoint, `AuthController` clears the session and redirects to `/login` with a "Session expired" message.
