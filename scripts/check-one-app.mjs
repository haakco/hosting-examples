// Sends one message to a running `one-app-many-processes` and waits for the worker's answer on the WebSocket.
const origin = process.argv[2];
const deadline = AbortSignal.timeout(30_000);
deadline.onabort = () => {
  console.error('no live answer within 30 seconds');
  process.exit(1);
};

const socket = new WebSocket(`${origin.replace('http', 'ws')}/ws`);
const answer = new Promise((resolve) => {
  socket.onmessage = (event) => resolve(JSON.parse(event.data));
});
await new Promise((resolve, reject) => {
  socket.onopen = resolve;
  socket.onerror = () => reject(new Error('the WebSocket did not open'));
});

const response = await fetch(`${origin}/api/messages`, { method: 'POST', body: JSON.stringify({ text: 'hello' }) });
if (response.status !== 202) throw new Error(`the API answered ${response.status}`);
const { result } = await answer;
if (result !== 'HELLO') throw new Error(`the worker answered ${result}`);
const page = await fetch(origin);
if (!(await page.text()).includes('<form>')) throw new Error('the page is missing');
console.log('page, API, queue worker and live updates work');
process.exit(0);
