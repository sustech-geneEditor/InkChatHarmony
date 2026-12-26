// Applied transactionally after migration of the existing encrypted 2.x/3.0 history.
export const TASK_SCHEMA: string[] = [
  'CREATE TABLE IF NOT EXISTS chat_tasks(id TEXT PRIMARY KEY,space TEXT,thread TEXT,state TEXT,question INTEGER,answer INTEGER,fragment TEXT,started INTEGER)',
  'CREATE INDEX IF NOT EXISTS task_by_state ON chat_tasks(space,state,thread)',
  'CREATE TABLE IF NOT EXISTS message_queue(id TEXT PRIMARY KEY,space TEXT,thread TEXT,priority INTEGER,body TEXT)',
  'CREATE INDEX IF NOT EXISTS queued_by_space ON message_queue(space,thread,priority)',
  'CREATE TABLE IF NOT EXISTS conversation_state(space TEXT,thread TEXT,draft TEXT,anchor INTEGER,offset REAL,follow INTEGER,paused TEXT,PRIMARY KEY(space,thread))',
  'CREATE TABLE IF NOT EXISTS task_notifications(id INTEGER PRIMARY KEY AUTOINCREMENT,task TEXT UNIQUE,space TEXT,thread TEXT,pos INTEGER,unread INTEGER,delivery TEXT)',
  'CREATE INDEX IF NOT EXISTS unread_by_thread ON task_notifications(space,unread,thread)',
  'CREATE TABLE IF NOT EXISTS pet_preferences(name TEXT PRIMARY KEY,body TEXT NOT NULL)'
];
