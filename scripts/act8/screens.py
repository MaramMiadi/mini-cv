"""Browser acceptance test on the ephemeral Actions cluster, via loopback port-forwards."""
import base64
import json
import os
import subprocess
import sys
import urllib.parse

from playwright.sync_api import sync_playwright

if os.environ.get("RUNNER_ENVIRONMENT") != "github-hosted":
    raise RuntimeError("Reserved for disposable CI")

def secret(namespace, name, key):
    data = subprocess.check_output(["kubectl", "-n", namespace, "get", "secret", name, "-o", "json"])
    return base64.b64decode(json.loads(data)["data"][key]).decode()

def capture(page, name):
    page.wait_for_timeout(4500)
    page.screenshot(path=f"reports/{name}.png", full_page=True)

with sync_playwright() as playwright:
    browser = playwright.chromium.launch(channel="chrome", headless=True)
    if sys.argv[1] == "argo":
        root = "https://127.0.0.1:18443"
        ctx = browser.new_context(ignore_https_errors=True, viewport={"width": 1600, "height": 950})
        response = ctx.request.post(root + "/api/v1/session", data={
            "username": "admin", "password": secret("argocd", "argocd-initial-admin-secret", "password")
        })
        assert response.ok, response.status
        ctx.add_cookies([{"name": "argocd.token", "value": response.json()["token"], "url": root}])
        page = ctx.new_page()
        page.goto(root + "/applications")
        page.get_by_text("portfolio-production", exact=True).first.wait_for(timeout=45000)
        capture(page, "applications")
    else:
        root = "http://127.0.0.1:13001"
        ctx = browser.new_context(viewport={"width": 1640, "height": 1750})
        response = ctx.request.post(root + "/login", data={
            "user": "admin", "password": secret("monitoring", "lab-grafana", "admin-password")
        })
        assert response.ok, response.status
        page = ctx.new_page()
        page.goto(root + "/d/portfolio8/portfolio?from=now-10m&to=now&var-env=gitops-dev&kiosk")
        page.get_by_text("Latence p95", exact=True).first.wait_for(timeout=45000)
        capture(page, "dashboard")
        page.goto(root + "/d/portfolio8/portfolio?from=now-10m&to=now&var-env=gitops-dev&var-correlation=" + sys.argv[2] + "&viewPanel=9")
        page.get_by_text(sys.argv[2], exact=False).first.wait_for(timeout=30000)
        capture(page, "correlation")
        panes = {"left": {"datasource": "portfolio-tempo", "queries": [{
            "refId": "A", "queryType": "traceql", "query": sys.argv[3],
            "datasource": {"uid": "portfolio-tempo", "type": "tempo"}}],
            "range": {"from": "now-15m", "to": "now"}}}
        page.goto(root + "/explore?schemaVersion=1&panes=" + urllib.parse.quote(json.dumps(panes)))
        page.get_by_text("INSERT contact_messages", exact=False).first.wait_for(timeout=30000)
        capture(page, "trace")
    browser.close()
