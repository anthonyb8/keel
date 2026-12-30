"""A stand-in for Linear for `keel auto`'s tests, holding issues in a JSON file.

Unlike linear-stub.py it filters by team, state and creation time, as `keel
auto` relies on Linear doing, serves two issues a page, and keeps the comments
it is sent. The file is read on every request, so a test edits it to file an
issue, and "down": true makes every request fail.

    python3 -I auto-stub.py <port file> <issues file> <expected key>
"""

import json
import sys
from http.server import BaseHTTPRequestHandler, HTTPServer

PORT_FILE, ISSUES, KEY = sys.argv[1:]


def fits(issue, where):
    """Whether an issue passes the creator and assignee parts of a filter, as Linear reads them: by case, and with no creator."""
    creator = issue.get("creator")
    return ((creator is None or creator["email"] not in where.get("creator", {}).get("email", {}).get("nin", []))
            and ("assignee" not in where or where["assignee"]["null"] == (issue.get("assignee") is None)))


def answer(query, v, held):
    if "teams(" in query:
        return {"teams": {"nodes": [{"states": {"nodes": [{"name": "Triage"}, {"name": "Todo"}]}}] if v["team"] == "END" else []}}
    if "AutoIssues" in query:
        w = v["where"]
        found = [i for i in held["issues"] if i["identifier"].startswith(w["team"]["key"]["eq"] + "-")
                 and i["createdAt"] > w.get("createdAt", {}).get("gt", "")
                 and w["state"].get("name", {}).get("eq", i["state"]) == i["state"] and fits(i, w)]
        found.sort(key=lambda i: i["createdAt"], reverse=True)
        start = int(v["after"] or 0)
        return {"issues": {"nodes": found[start:start + 2],
                           "pageInfo": {"hasNextPage": start + 2 < len(found), "endCursor": str(start + 2)}}}
    if "commentCreate" in query:
        issue = next(i for i in held["issues"] if "uuid-" + i["identifier"] == v["issueId"])
        issue["comments"].append(v["body"])
        with open(ISSUES, "w") as f:
            json.dump(held, f)
        return {"commentCreate": {"comment": {"url": issue["url"] + "#comment"}}}
    issue = next((i for i in held["issues"] if i["identifier"] == v["id"]), None)
    if issue is None:
        return None
    if "AutoId" in query:
        return {"issue": {"id": "uuid-" + issue["identifier"]}}
    return {"issue": {"assignee": None, "creator": None, **issue, "team": {"key": issue["identifier"].split("-")[0]}, "labels": {"nodes": []},
                      "comments": {"nodes": [{"body": c, "user": None} for c in issue["comments"]]}}}


class Handler(BaseHTTPRequestHandler):
    def do_POST(self):
        body = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
        with open(ISSUES) as f:
            held = json.load(f)
        if held.get("down"):
            return self.reply(502, b"<html>bad gateway</html>")
        if self.headers.get("Authorization") != KEY:
            return self.reply(400, {"errors": [{"message": "Authentication required"}]})
        data = answer(body["query"], body["variables"], held)
        self.reply(200, {"data": data} if data else {"errors": [{"message": "Entity not found"}]})

    def reply(self, code, payload):
        out = payload if isinstance(payload, bytes) else json.dumps(payload).encode()
        self.send_response(code)
        self.send_header("Content-Length", str(len(out)))
        self.end_headers()
        self.wfile.write(out)

    def log_message(self, *args):
        pass


server = HTTPServer(("127.0.0.1", 0), Handler)
with open(PORT_FILE, "w") as f:
    f.write(str(server.server_address[1]))
server.serve_forever()
