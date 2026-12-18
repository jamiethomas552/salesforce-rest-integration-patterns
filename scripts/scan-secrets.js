// Fails the build if anything that looks like a credential is committed.
const fs = require("fs");
const path = require("path");

const patterns = [
    { name: "Salesforce session/access token", re: /00D[A-Za-z0-9]{12,15}![A-Za-z0-9._]{20,}/ },
    { name: "SFDX auth URL", re: /force:\/\/[^\s"']+@[^\s"']+/ },
    { name: "AWS access key", re: /AKIA[0-9A-Z]{16}/ },
    { name: "Private key", re: /-----BEGIN (RSA |EC |OPENSSH )?PRIVATE KEY-----/ },
    { name: "GitHub token", re: /gh[pousr]_[A-Za-z0-9]{30,}/ },
    { name: "Hard-coded password", re: /password\s*[:=]\s*['"][^'"\s]{6,}['"]/i }
];
const skip = new Set(["node_modules", ".git", ".sf", ".sfdx", "coverage", "scripts"]);
let findings = 0;

function walk(dir) {
    for (const entry of fs.readdirSync(dir, { withFileTypes: true })) {
        if (skip.has(entry.name)) continue;
        const full = path.join(dir, entry.name);
        if (entry.isDirectory()) {
            walk(full);
        } else {
            const text = fs.readFileSync(full, "utf8");
            for (const p of patterns) {
                if (p.re.test(text)) {
                    console.error(`Possible ${p.name} in ${full}`);
                    findings++;
                }
            }
        }
    }
}

walk(process.cwd());
if (findings > 0) {
    process.exit(1);
}
console.log("No secrets found.");
