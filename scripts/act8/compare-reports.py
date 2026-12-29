"""Compare two exported ZAP JSON reports offline. Do not print URLs, cookies or payloads."""
import collections
import json
import sys

def read(path):
    with open(path, encoding="utf-8") as stream:
        sites = json.load(stream)["site"]
    if not sites:
        raise ValueError("Empty report")
    counts = collections.Counter()
    for site in sites:
        for alert in site["alerts"]:
            counts[int(alert["pluginid"])] += len(alert["instances"])
    return {site["@name"] for site in sites}, counts

if __name__ == "__main__":
    before, after = map(read, sys.argv[1:3])
    if before[0] != after[0]:
        raise ValueError("Different sites")
    print("Rule | Before | After")
    for rule in sorted(before[1].keys() | after[1].keys()):
        print(rule, before[1][rule], after[1][rule], sep=" | ")
    if not any(count > 0 and not after[1][rule] for rule, count in before[1].items()):
        sys.exit("No finding removed from the second report")
