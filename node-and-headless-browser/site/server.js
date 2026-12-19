// A page-to-PDF endpoint that drives a headless browser running as another application.
//
// BROWSER_URL is `host:port`, delivered by Hosting from `{service: browser, field: url}`. Chrome's DevTools
// endpoint answers a request only when its Host header is an IP address or localhost, so the host name is
// resolved first and every request goes to the address.
import { lookup } from "node:dns/promises";
import { createServer } from "node:http";

const [browserHost, browserPort] = (process.env.BROWSER_URL ?? "localhost:9222").split(":");
const port = Number(process.env.PORT ?? 3000);

async function browserAddress() {
  const { address } = await lookup(browserHost);
  return `${address}:${browserPort}`;
}

/** One DevTools session: send a command, get its result. */
function session(url) {
  const socket = new WebSocket(url);
  const waiting = new Map();
  let next = 0;
  socket.addEventListener("message", ({ data }) => {
    const message = JSON.parse(data);
    waiting.get(message.id)?.(message);
    waiting.delete(message.id);
  });
  const opened = new Promise((resolve, reject) => {
    socket.addEventListener("open", resolve);
    socket.addEventListener("error", () => reject(new Error("The browser refused the DevTools connection.")));
  });
  return {
    async send(method, params = {}, sessionId) {
      await opened;
      const id = ++next;
      const answer = new Promise((resolve) => waiting.set(id, resolve));
      socket.send(JSON.stringify({ id, method, params, sessionId }));
      const { result, error } = await answer;
      if (error) throw new Error(`${method}: ${error.message}`);
      return result;
    },
    close: () => socket.close(),
  };
}

async function renderPdf(html) {
  const address = await browserAddress();
  const version = await (await fetch(`http://${address}/json/version`)).json();
  const browser = session(`ws://${address}${new URL(version.webSocketDebuggerUrl).pathname}`);
  try {
    const { targetId } = await browser.send("Target.createTarget", { url: "about:blank" });
    const { sessionId } = await browser.send("Target.attachToTarget", { targetId, flatten: true });
    const { frameTree } = await browser.send("Page.getFrameTree", {}, sessionId);
    await browser.send("Page.setDocumentContent", { frameId: frameTree.frame.id, html }, sessionId);
    const { data } = await browser.send("Page.printToPDF", {}, sessionId);
    await browser.send("Target.closeTarget", { targetId });
    return Buffer.from(data, "base64");
  } finally {
    browser.close();
  }
}

createServer(async (request, response) => {
  try {
    if (request.url === "/up") {
      // Ready only when the browser answers, so a deploy waits for the reference to work.
      await fetch(`http://${await browserAddress()}/json/version`);
      response.writeHead(200).end("ok\n");
      return;
    }
    const pdf = await renderPdf("<h1>Rendered by a private headless browser</h1>");
    response.writeHead(200, { "content-type": "application/pdf" }).end(pdf);
  } catch (error) {
    response.writeHead(503, { "content-type": "text/plain" }).end(`${error.message}\n`);
  }
}).listen(port, () => console.log(`listening on ${port}`));
