// What the processes share. Hosting gives each of them DATABASE_URL.
export const connectionString = process.env.DATABASE_URL;
export const QUEUE = 'shout';
export const CHANNEL = 'messages_changed';
