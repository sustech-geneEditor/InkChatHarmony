// Additive migration. The archive, memory and task format markers remain independent.
export const FILE_SCHEMA: string[] = [
  'CREATE TABLE IF NOT EXISTS attachments(id TEXT PRIMARY KEY,space TEXT NOT NULL,thread TEXT NOT NULL,meta TEXT NOT NULL,thumb TEXT NOT NULL)',
  'CREATE INDEX IF NOT EXISTS files_by_owner ON attachments(space,thread)',
  'CREATE TABLE IF NOT EXISTS attachment_chunks(id TEXT,seq INTEGER,bytes BLOB NOT NULL,PRIMARY KEY(id,seq))',
  'CREATE TABLE IF NOT EXISTS attachment_refs(space TEXT,thread TEXT,owner TEXT,seq INTEGER,id TEXT,detail INTEGER,ocr INTEGER,PRIMARY KEY(space,thread,owner,seq),UNIQUE(space,thread,owner,id))',
  'CREATE INDEX IF NOT EXISTS refs_by_file ON attachment_refs(id)',
  'CREATE TABLE IF NOT EXISTS attachment_pages(id TEXT,page INTEGER,first_line INTEGER,last_line INTEGER,source TEXT,body TEXT,PRIMARY KEY(id,page))',
  'CREATE TABLE IF NOT EXISTS document_jobs(id TEXT PRIMARY KEY,space TEXT,thread TEXT,question INTEGER,body TEXT,state TEXT,updated INTEGER)',
  'CREATE UNIQUE INDEX IF NOT EXISTS reading_by_thread ON document_jobs(space,thread)',
  'CREATE TABLE IF NOT EXISTS document_parts(job TEXT,seq INTEGER,body TEXT,PRIMARY KEY(job,seq))'
];

export const FORGET_FILES: string[] = [
  'DELETE FROM document_parts WHERE job IN (SELECT id FROM document_jobs WHERE space=? AND thread=?)',
  'DELETE FROM document_jobs WHERE space=? AND thread=?',
  'DELETE FROM attachment_refs WHERE space=? AND thread=?',
  'DELETE FROM attachment_pages WHERE id IN (SELECT id FROM attachments WHERE space=? AND thread=?)',
  'DELETE FROM attachment_chunks WHERE id IN (SELECT id FROM attachments WHERE space=? AND thread=?)',
  'DELETE FROM attachments WHERE space=? AND thread=?'
];
