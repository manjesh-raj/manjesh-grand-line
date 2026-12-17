# 2026-12-17 - Log Out knows about Google sign-in

`fm/grandline-google-signin-lock` made Google sign-in the app lock's second mode.
Log Out read only the password switch, so with Google on it could say the lock was off, or ask for a password that no longer opens the app.

- `HelmConfirm` 1.0.0 → 1.0.1 (patch): `confirmLogout` counts either mode of the lock as on, and names the way back in for the mode in force.
