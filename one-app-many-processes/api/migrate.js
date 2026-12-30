// The release step: runs once per deploy, before the new release takes over. Safe to run again.
import pg from 'pg';
import { PgBoss } from 'pg-boss';
import { connectionString, QUEUE } from './settings.js';

const db = new pg.Client({ connectionString });
await db.connect();
await db.query(`
  create table if not exists messages (
    id bigint generated always as identity primary key,
    text text not null,
    result text,
    created_at timestamptz not null default now()
  )`);
await db.end();

// The queue keeps its jobs in the same database, in tables of its own.
const boss = new PgBoss(connectionString);
await boss.start();
await boss.createQueue(QUEUE, { retryLimit: 3, retryBackoff: true });
await boss.stop();
console.log('database is ready');
