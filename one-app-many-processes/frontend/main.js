// Every address is relative, so the same build works on any domain.
const list = document.querySelector('#messages');
const status = document.querySelector('#status');
const form = document.querySelector('form');

function show(message) {
  let item = document.getElementById(`message-${message.id}`);
  if (!item) {
    item = document.createElement('li');
    item.id = `message-${message.id}`;
    list.prepend(item);
  }
  // The live answer can arrive before the API's own reply, which knows no result yet.
  if (message.result || !item.dataset.done) item.textContent = `${message.text} → ${message.result ?? 'waiting for the worker'}`;
  if (message.result) item.dataset.done = 'yes';
}

async function load() {
  const response = await fetch('/api/messages');
  if (response.ok) for (const message of (await response.json()).reverse()) show(message);
}

function connect() {
  const socket = new WebSocket('/ws');
  socket.onopen = () => {
    status.textContent = 'Live updates are on.';
    load().catch(() => {}); // Catch up on anything that changed while the connection was away.
  };
  socket.onmessage = (event) => show(JSON.parse(event.data));
  socket.onclose = () => {
    status.textContent = 'Live updates stopped. Connecting again…';
    setTimeout(connect, 2_000);
  };
}

form.addEventListener('submit', async (event) => {
  event.preventDefault();
  const response = await fetch('/api/messages', {
    method: 'POST',
    headers: { 'content-type': 'application/json' },
    body: JSON.stringify({ text: form.text.value }),
  }).catch(() => null);
  if (!response?.ok) {
    status.textContent = 'The message was not sent. Try again.';
    return;
  }
  show(await response.json());
  form.reset();
});

connect();
