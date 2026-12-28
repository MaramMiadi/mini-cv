import subprocess, time
from selenium import webdriver
from selenium.webdriver.support.ui import WebDriverWait
from selenium.webdriver.common.by import By

address = subprocess.check_output(["kubectl", "get", "nodes", "-o", 'jsonpath={.items[0].status.addresses[?(@.type=="InternalIP")].address}'], text=True)
pin = subprocess.check_output("openssl x509 -in reports/portfolio.crt -pubkey -noout | openssl pkey -pubin -outform der | openssl dgst -sha256 -binary | openssl base64", shell=True, text=True).strip()
opts = webdriver.ChromeOptions()
opts.add_argument("--host-resolver-rules=MAP portfolio.local " + address)
opts.add_argument("--ignore-certificate-errors-spki-list=" + pin)
opts.add_argument("--window-size=1420,940")
opts.add_argument("--window-position=0,0")
with webdriver.Chrome(options=opts) as driver:
    for name, path, needle in [("home", "/", "Maram"), ("project", "/projects/mini-cv", "Mini CV"), ("https", "/api/health", "devsecops-api")]:
        driver.get("https://portfolio.local" + path)
        WebDriverWait(driver, 40).until(lambda d: needle.lower() in d.find_element(By.TAG_NAME, "body").text.lower())
        time.sleep(1)
        subprocess.run(["import", "-window", "root", "reports/" + name + ".png"], check=True)
        print(driver.current_url, needle)
