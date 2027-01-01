import type { MemoryDatabase } from '../MemoryDatabase';
import { limitTo } from './PetPhysics';
import { sensitiveSearch } from '../WebSearch';

export class PetPreferences {
  // Existing 3.1 preferences have no species. Keep all other fields, including enabled.
  species: string = 'squid';
  enabled: boolean = true;
  name: string = '墨仔';
  size: number = 72;
  energy: number = 2;
  roam: boolean = true;
  physics: boolean = true;
  gravity: boolean = true;
  work: boolean = true;
  financeMode: string = 'auto';
  financeEggs: boolean = true;
  envelope: boolean = true;
  avoid: boolean = true;
  haptics: boolean = true;
  recent: boolean = true;
  position: number = 0.12;
  vertical: number = 1;
  // floor, placed, left, right or top. topDock is the separate recent-card fallback.
  dock: string = 'floor';
  rail: boolean = true;
  lastVisit: number = 0;
  topDock: boolean = false;
}

export function cleanPreferences(raw: PetPreferences): PetPreferences {
  const clean = new PetPreferences();
  clean.species = raw.species === undefined || raw.species === 'squid' ? 'squid' : 'crab';
  clean.enabled = raw.enabled !== false;
  clean.name = typeof raw.name === 'string' && !sensitiveSearch(raw.name) ?
    Array.from(raw.name.trim().replace(/[\r\n\t]/g, '')).slice(0, 12).join('') || '墨仔' : '墨仔';
  clean.size = Number.isFinite(raw.size) ? Math.round(limitTo(raw.size, 48, 96)) : 72;
  clean.energy = Number.isFinite(raw.energy) ? Math.round(limitTo(raw.energy, 0, 2)) : 2;
  clean.roam = raw.roam !== false;
  clean.physics = raw.physics !== false;
  clean.gravity = typeof raw.gravity === 'boolean' ? raw.gravity : clean.physics;
  clean.work = raw.work !== false;
  clean.financeMode = ['daily','investor'].includes(raw.financeMode) ? raw.financeMode : 'auto';
  clean.financeEggs = raw.financeEggs !== false;
  clean.envelope = raw.envelope !== false;
  clean.avoid = raw.avoid !== false;
  clean.haptics = raw.haptics !== false;
  clean.recent = raw.recent !== false;
  clean.position = Number.isFinite(raw.position) ? limitTo(raw.position, 0, 1) : 0.12;
  clean.vertical = Number.isFinite(raw.vertical) ? limitTo(raw.vertical, 0, 1) : 1;
  clean.dock = ['placed','left','right','top'].includes(raw.dock) ? raw.dock : 'floor';
  if (clean.dock === 'top') {
    clean.vertical = 0;
  } else if (clean.dock === 'left' || clean.dock === 'right') {
    clean.position = clean.dock === 'left' ? 0 : 1;
  } else if (clean.dock === 'floor') {
    clean.vertical = 1;
  }
  if (clean.gravity && clean.dock === 'placed') {
    // A saved mid-air placement from a drag-only build is no longer a platform.
    clean.dock = 'floor';
    clean.vertical = 1;
  }
  clean.rail = raw.rail !== false;
  clean.lastVisit = Number.isFinite(raw.lastVisit) ? raw.lastVisit : 0;
  clean.topDock = raw.topDock === true;
  return clean;
}

export function loadPet(db: MemoryDatabase): PetPreferences {
  try {
    const raw = db.first("SELECT body FROM pet_preferences WHERE name='local'");
    if (raw) {
      return cleanPreferences(JSON.parse(raw) as PetPreferences);
    }
  } catch {
    // Invalid settings do not prevent encrypted chat history from opening.
  }
  return new PetPreferences();
}

export function savePet(db: MemoryDatabase, value: PetPreferences): void {
  db.run('INSERT OR REPLACE INTO pet_preferences(name,body) VALUES(?,?)', ['local', JSON.stringify(cleanPreferences(value))]);
}
