// Renders README screenshots with headless Chromium (Playwright):
//   1. Swagger UI served by the app running in the kind cluster (overview + live call).
//   2. Terminal-style pages built from real command output captured by capture.sh.
import { readFile, readdir, mkdir } from 'node:fs/promises';
import { existsSync } from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { chromium } from 'playwright';

const here = path.dirname(fileURLToPath(import.meta.url));
const root = path.resolve(here, '..', '..');
const captures = path.join(root, '.artifacts', 'screenshots');
const outDir = path.join(root, 'docs', 'screenshots');
const appUrl = process.env.APP_URL ?? 'http://127.0.0.1:8090';

const titles = {
  'kubectl-resources': 'kind cluster: workload resources',
  'helm-test-smoke': 'post-deploy verification: helm test + smoke test',
  'hpa-autoscaling': 'HorizontalPodAutoscaler reacting to CPU load',
  'image-security': 'container image: size, non-root, distroless, Trivy',
  'quality-gates': 'quality gates: ruff, pytest, hadolint, actionlint',
  'iac-validation': 'IaC validation: helm lint, kubeconform, terraform',
};

const escapeHtml = (s) =>
  s.replaceAll('&', '&amp;').replaceAll('<', '&lt;').replaceAll('>', '&gt;');

function highlight(line) {
  const esc = escapeHtml(line);
  if (line.startsWith('$ ')) {
    const [cmd, ...comment] = esc.slice(2).split('   # ');
    const note = comment.length ? `<span class="c">   # ${comment.join('   # ')}</span>` : '';
    return `<span class="p">$</span> <span class="cmd">${cmd}</span>${note}`;
  }
  if (line.startsWith('# ')) return `<span class="c">${esc}</span>`;
  return esc
    .replace(/\b(PASS|OK|Success!|PASSED|Running|Ready|deployed|Succeeded|All checks passed!|condition met)\b/g, '<span class="g">$1</span>')
    .replace(/\b(FAIL|FAILED|Error|error)\b/g, '<span class="r">$1</span>')
    .replace(/(Valid: \d+, Invalid: 0, Errors: 0)/g, '<span class="g">$1</span>')
    .replace(/(Total: 0 \(HIGH: 0, CRITICAL: 0\))/g, '<span class="g">$1</span>')
    .replace(/(no findings|0 chart\(s\) failed|already formatted|all files formatted|Required test coverage of \d+% reached[^<]*)/g, '<span class="g">$1</span>')
    .replace(/(\d+ passed)/g, '<span class="g">$1</span>')
    .replace(/(^\s*==&gt;.*$)/g, '<span class="b">$1</span>');
}

function terminalPage(title, body) {
  const lines = body.replace(/\s+$/, '').replace(/\n{3,}/g, '\n\n').split('\n').map(highlight).join('\n');
  return `<!doctype html><html><head><meta charset="utf-8"><style>
  :root { color-scheme: dark; }
  body { margin: 0; padding: 28px; background: #0d1117; display: inline-block; }
  .window { background: #010409; border: 1px solid #30363d; border-radius: 10px;
    box-shadow: 0 12px 40px rgba(0,0,0,.55); overflow: hidden; min-width: 980px; max-width: 1544px; }
  .bar { height: 38px; background: #161b22; border-bottom: 1px solid #30363d; display: flex;
    align-items: center; padding: 0 14px; gap: 8px; position: relative; }
  .dot { width: 12px; height: 12px; border-radius: 50%; }
  .title { position: absolute; left: 0; right: 0; text-align: center; color: #8b949e;
    font: 13px/1 "DejaVu Sans", "Liberation Sans", sans-serif; pointer-events: none; }
  pre { margin: 0; padding: 18px 22px 22px; color: #c9d1d9; white-space: pre-wrap; overflow-wrap: anywhere;
    font: 14px/1.2 "JetBrains Mono", "DejaVu Sans Mono", "Liberation Mono", monospace; }
  .p { color: #3fb950; font-weight: 700; } .cmd { color: #e6edf3; font-weight: 700; }
  .c { color: #8b949e; font-style: italic; } .g { color: #3fb950; } .r { color: #f85149; }
  .b { color: #58a6ff; }
  </style></head><body><div class="window"><div class="bar">
  <span class="dot" style="background:#ff5f56"></span><span class="dot" style="background:#ffbd2e"></span>
  <span class="dot" style="background:#27c93f"></span><span class="title">${escapeHtml(title)}</span>
  </div><pre>${lines}</pre></div></body></html>`;
}

async function renderTerminals(context) {
  if (!existsSync(captures)) {
    console.warn(`No captures in ${captures}; run scripts/screenshots/capture.sh first.`);
    return;
  }
  const files = (await readdir(captures)).filter((f) => f.endsWith('.txt')).sort();
  for (const file of files) {
    const name = path.basename(file, '.txt');
    const body = await readFile(path.join(captures, file), 'utf8');
    const page = await context.newPage();
    await page.setContent(terminalPage(titles[name] ?? name, body));
    const target = path.join(outDir, `${name}.png`);
    await page.locator('body').screenshot({ path: target });
    await page.close();
    console.log(`wrote ${path.relative(root, target)}`);
  }
}

async function renderSwagger(context) {
  const page = await context.newPage();
  await page.goto(`${appUrl}/docs`, { waitUntil: 'networkidle' });
  await page.waitForSelector('.swagger-ui .opblock');
  let target = path.join(outDir, 'swagger-ui.png');
  await page.screenshot({ path: target, fullPage: true });
  console.log(`wrote ${path.relative(root, target)}`);

  // Execute GET /version from the browser to show a live response from the cluster.
  const op = page.locator('#operations-operations-version_version_get');
  await op.locator('.opblock-summary').click();
  await op.locator('button.try-out__btn').click();
  await op.locator('button.execute').click();
  await op.locator('.live-responses-table .response-col_status').first().waitFor();
  // Keep the live server response only; drop the static "Responses" documentation below it.
  await op.evaluate((el) => {
    const live = el.querySelector('.live-responses-table');
    el.querySelectorAll('.responses-table:not(.live-responses-table)').forEach((t) => t.remove());
    el.querySelectorAll('h4').forEach((h) => {
      const after = live && live.compareDocumentPosition(h) & Node.DOCUMENT_POSITION_FOLLOWING;
      if (after && h.textContent.trim() === 'Responses') h.remove();
    });
  });
  await op.scrollIntoViewIfNeeded();
  target = path.join(outDir, 'swagger-live-response.png');
  await op.screenshot({ path: target });
  console.log(`wrote ${path.relative(root, target)}`);
  await page.close();
}

const browser = await chromium.launch();
try {
  await mkdir(outDir, { recursive: true });
  const context = await browser.newContext({
    viewport: { width: 1600, height: 1000 },
    deviceScaleFactor: 2,
    colorScheme: 'dark',
  });
  await renderSwagger(context);
  await renderTerminals(context);
} finally {
  await browser.close();
}
