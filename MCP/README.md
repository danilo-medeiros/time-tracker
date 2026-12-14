# Time Tracker MCP server

The server runs as a local `stdio` subprocess. Build it on macOS with Swift 6.1 or later. The macOS app has its own Swift 5.9 package.

## Build and connect

From the repository root, run

```sh
swift build --package-path MCP -c release --force-resolved-versions
swift build --package-path MCP -c release --force-resolved-versions --show-bin-path
```

Append `/TimeTrackerMCP` to the printed directory and use that absolute path as the command in your MCP client. For clients that use an `mcpServers` JSON configuration, the entry looks like this.

```json
{
  "mcpServers": {
    "time-tracker": {
      "command": "/absolute/path/from/show-bin-path/TimeTrackerMCP",
      "args": []
    }
  }
}
```

The server uses the same Application Support store as Time Tracker, including the legacy `Clockify Bar` location if applicable. To use a disposable store, set `args` to `["--store", "/absolute/path/to/test/tracking.json"]`. The app picks up external saves within about two seconds while its tracker window is open. If Calendar sync is enabled, changes to completed sessions sync through the app. Changes made while the app is closed sync when it next opens.

## Tools

| Workflow | Read | Write |
| --- | --- | --- |
| Timers | `get_running_timer`, `list_recent_activities` | `start_timer`, `stop_timer` |
| Session history | `list_entries`, `get_entry` | `create_completed_entry`, `update_entry`, `delete_entry` |
| Reports | `get_time_report` | |
| Projects | `list_projects` | `create_project`, `update_project` |
| Billing setup | `list_billing_clients`, `get_billing_issuer` | `create_billing_client`, `update_billing_client`, `update_billing_issuer` |
| Invoices | `preview_invoice`, `list_invoices`, `get_invoice` | `issue_invoice` |

- To resume an activity, pass its completed entry ID as `copy_entry_id` to `start_timer`. Pass the running entry ID to `stop_timer`.
- For edits and deletion, use the revision returned by the corresponding read tool. Omit patch fields to keep their saved values. For optional assignments, colors, and hourly rates, pass `null` to clear the value.
- Entry timestamps use RFC 3339. Reports accept local dates as `YYYY-MM-DD` and invoices accept months as `YYYY-MM`. Reports and invoice previews use the Mac’s current time zone unless a time zone is supplied.
- To issue an invoice, review `preview_invoice` and pass its `revision` and `time_zone` to `issue_invoice`. Amounts and hourly rates use decimal strings. The issued invoice is saved locally and can be exported to PDF from the app.
- List tools with pagination return `next_offset` when more results are available.

Run the protocol smoke test with Python 3 and the path to the built executable. The test starts two server processes against a temporary store.

```sh
python3 MCP/Tests/smoke.py "/absolute/path/from/show-bin-path/TimeTrackerMCP"
```
