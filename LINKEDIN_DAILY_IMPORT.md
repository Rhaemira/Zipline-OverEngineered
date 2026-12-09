# LinkedIn Daily Zip import

Zipline can already turn a board screenshot into a playable puzzle:

1. Open **LinkedIn Daily Zip** from the `+` menu.
2. Start the daily puzzle and take a screenshot of the complete board.
3. Return to Zipline and choose `+` → **Scan a puzzle screenshot**.
4. Review the recognized checkpoints and walls before loading the board.

LinkedIn publishes a new shared puzzle each day at midnight Pacific Time. Its public game page exposes the current puzzle number and a **Start game** action, but the board itself is loaded inside the interactive game. LinkedIn does not document a public API for retrieving the board definition.

For that reason, Zipline does not sign in as the user, scrape private endpoints, store LinkedIn session cookies, or pretend that it can automatically import a board it cannot actually retrieve. A fully automatic importer would need an authorized, stable puzzle-data feed from LinkedIn. The screenshot route uses Zipline's existing on-device board-recognition flow instead.
