// The queue worker: a second process of the same application.
import pg from 'pg';
import { PgBoss } from 'pg-boss';
import { CHANNEL, connectionString, QUEUE } from './settings.js';

const db = new pg.Pool({ connectionString, max: 2 });
db.on('error', (error) => console.error('database connection lost:', error.message));
const boss = new PgBoss(connectionString);
boss.on('error', (error) => console.error('queue:', error.message));
await boss.start();

await boss.work(QUEUE, async ([job]) => {
  const { rows } = await db.query(
    'update messages set result = upper(text) where id = $1 returning id, text, result',
    [job.data.id],
  );
  if (rows.length === 0) return; // The nightly job removed it.
  await db.query('select pg_notify($1, $2)', [CHANNEL, JSON.stringify(rows[0])]);
  console.log(`message ${rows[0].id} done`);
});
console.log('waiting for jobs');

process.once('SIGTERM', async () => {
  await boss.stop({ graceful: true }); // Finish the job in hand first.
  process.exit(0);
});
