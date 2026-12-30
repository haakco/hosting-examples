// The nightly job: starts, does one thing and stops.
import pg from 'pg';
import { connectionString } from './settings.js';

const db = new pg.Client({ connectionString });
await db.connect();
const { rowCount } = await db.query("delete from messages where created_at < now() - interval '7 days'");
await db.end();
console.log(`removed ${rowCount} old messages`);
