"""Exercise the Time Tracker MCP binary over stdio using a disposable store."""
import json
import signal
import subprocess
import sys
import tempfile
from contextlib import contextmanager
from pathlib import Path


@contextmanager
def connection(binary, store):
    with subprocess.Popen(
        [binary, "--store", str(store)],
        stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True,
    ) as process:
        sequence = 0

        def send(method, params=None, *, notification=False):
            nonlocal sequence
            message = {"jsonrpc": "2.0", "method": method}
            if params is not None:
                message["params"] = params
            if not notification:
                sequence += 1
                message["id"] = sequence
            process.stdin.write(json.dumps(message) + "\n")
            process.stdin.flush()
            if notification:
                return None
            line = process.stdout.readline()
            assert line, f"Server closed stdout during {method}"
            response = json.loads(line)
            assert response.get("id") == sequence, response
            assert "error" not in response, response
            return response["result"]

        try:
            initialized = send("initialize", {
                "protocolVersion": "2025-11-25",
                "capabilities": {"experimental": {"codex/auth-change": {}}},
                "clientInfo": {"name": "time-tracker-smoke", "version": "1"},
            })
            assert "tools" in initialized["capabilities"]
            send("notifications/initialized", notification=True)
            yield send
        finally:
            process.stdin.close()
            try:
                process.wait(timeout=5)
            except subprocess.TimeoutExpired:
                process.kill()
                process.wait()
                raise
            assert process.returncode == 0, process.returncode


def call(send, tool, *, error=None, **arguments):
    result = send("tools/call", {"name": tool, "arguments": arguments})
    output = result["structuredContent"]
    if error is not None:
        assert result.get("isError") and output["code"] == error, result
    else:
        assert not result.get("isError"), result
        assert json.loads(result["content"][0]["text"]) == output
    return output


def check_tools(send):
    tools = send("tools/list")["tools"]
    definitions = {tool["name"]: tool for tool in tools}
    assert len(definitions) == len(tools) == 22
    assert definitions["list_entries"]["annotations"]["readOnlyHint"]
    assert definitions["delete_entry"]["annotations"]["destructiveHint"]
    assert not definitions["start_timer"]["annotations"]["destructiveHint"]
    assert all(not tool["inputSchema"]["additionalProperties"] for tool in tools)


def exercise(send, other):
    assert call(send, "get_running_timer") == {"timer": None}
    call(send, "list_entries", error="invalid_arguments", limit=0)
    call(send, "list_projects", error="invalid_arguments", typo=True)
    call(send, "create_completed_entry", description="Invalid date", start="2025-02-31T12:00:00Z",
         end="2025-03-04T12:00:00Z", error="invalid_arguments")
    issuer = call(send, "get_billing_issuer")["issuer"]
    call(send, "update_billing_issuer", revision=issuer["revision"], name="Example Business")
    client = call(send, "create_billing_client", name="Example Client", currency="EUR",
                  hourly_rate="60")["client"]
    assert call(send, "list_billing_clients")["clients"] == [client]
    project = call(send, "create_project", name="Design", client_id=client["id"],
                   billable=True, color="purple")["project"]
    assert call(other, "list_projects")["projects"] == [project]

    running = call(send, "start_timer", description="Sketch", project_id=project["id"])["timer"]
    assert call(other, "get_running_timer")["timer"] == running
    call(other, "start_timer", description="Second timer", error="timer_already_running")
    stopped = call(other, "stop_timer", id=running["id"])["entry"]
    assert stopped["end"] and stopped["billable"]
    copied = call(send, "start_timer", copy_entry_id=stopped["id"])["timer"]
    assert copied["project_id"] == project["id"] and copied["billable"]
    call(other, "stop_timer", id=stopped["id"], error="timer_already_stopped")
    assert call(other, "get_running_timer")["timer"]["id"] == copied["id"]
    stopped_copy = call(send, "stop_timer", id=copied["id"])["entry"]
    assert len(call(send, "list_recent_activities")["activities"]) == 1

    session = call(send, "create_completed_entry", description="Review", project_id=project["id"],
                   start="2025-01-11T23:30:00Z", end="2025-01-12T00:30:00Z")["entry"]
    assert session["duration_seconds"] == 3600 and session["billable"]
    entries = call(send, "list_entries", limit=1)
    assert entries["total"] == 3 and entries["next_offset"] == 1
    assert call(send, "list_entries", query="reviÉw")["entries"] == [session]
    assert call(send, "get_entry", id=session["id"])["entry"] == session
    report = call(send, "get_time_report", period="month", date="2025-01-11", time_zone="UTC")
    assert report["total_seconds"] == 3600
    assert [day["duration_seconds"] for day in report["days"][10:12]] == [1800, 1800]

    pending = {"client_id": client["id"], "month": "2025-01", "time_zone": "UTC"}
    preview = call(send, "preview_invoice", **pending)
    assert preview["can_issue"] and preview["draft"]["total_amount"] == "60"
    edited = call(other, "update_entry", id=session["id"], revision=session["revision"],
                  end="2025-01-12T01:00:00Z")["entry"]
    call(send, "delete_entry", id=session["id"], revision=session["revision"], error="conflict")
    call(send, "issue_invoice", **pending, revision=preview["revision"], error="draft_changed")
    preview = call(send, "preview_invoice", **pending)
    invoice = call(send, "issue_invoice", **pending, revision=preview["revision"])["invoice"]
    assert invoice["number"] == "INV-0001" and invoice["total_amount"] == "90"
    call(other, "issue_invoice", **pending, revision=preview["revision"], error="invoice_already_issued")

    call(send, "update_billing_client", id=client["id"], revision=client["revision"], hourly_rate=None)
    project = call(send, "update_project", id=project["id"], revision=project["revision"],
                   color=None, client_id=None)["project"]
    assert project["color"] is None and project["client_id"] is None
    call(send, "delete_entry", id=edited["id"], revision=edited["revision"])
    call(send, "delete_entry", id=stopped_copy["id"], revision=stopped_copy["revision"])
    assert call(send, "list_invoices", month="2025-01")["total"] == 1
    assert call(send, "get_invoice", number=invoice["number"])["invoice"] == invoice
    return invoice


if __name__ == "__main__":
    signal.alarm(40)
    with tempfile.TemporaryDirectory() as directory:
        store = Path(directory) / "tracking.json"
        with connection(sys.argv[1], store) as send, connection(sys.argv[1], store) as other:
            check_tools(send)
            issued = exercise(send, other)
        with connection(sys.argv[1], store) as send:
            assert call(send, "get_invoice", number=issued["number"])["invoice"] == issued
            assert call(send, "list_entries")["total"] == 1
    print("MCP stdio smoke test passed")
