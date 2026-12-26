import { Citation, publicHost, SearchInfo, searchSpans, SearchSpan, SourceLink } from '../WebSearch';
import { tokenEstimate } from '../Chat';
import { formulaPieces, FormulaPiece } from '../Formula';
import { ToolResult } from './AgentTypes';

interface SourceRecord {
  id: string;
  title: string;
  site: string;
  published: string;
}

interface EvidencePacket {
  status: string;
  summary: string;
  sources: SourceRecord[];
}

// Provider offsets refer to the research response, never to the final prose.
// Stable S numbers survive a second query and are mapped to display order once.
export class SearchEvidence {
  private links: SourceLink[] = [];
  private info: SearchInfo = new SearchInfo();

  add(result: ToolResult): string {
    const packet: EvidencePacket = { status: result.status, summary: '', sources: [] };
    this.info.http = result.http;
    const batch = result.info;
    if (!batch?.completed) {
      return JSON.stringify(packet);
    }
    this.info.completed = true;
    const ids: string[] = [];
    batch.sources.forEach((source: SourceLink) => {
      let i = this.links.findIndex((link: SourceLink): boolean => link.url === source.url);
      const fresh = i < 0;
      if (fresh) {
        i = this.links.length;
      }
      const id = 'S' + (i + 1).toString();
      const record: SourceRecord = { id: id, title: source.title, site: publicHost(source.url), published: source.published };
      // Leave room for a follow-up and expose only IDs actually returned to the model.
      if (packet.sources.length < 10 && i < 20 &&
        tokenEstimate(JSON.stringify(packet)) + tokenEstimate(JSON.stringify(record)) < 900) {
        if (fresh) {
          source.cited = false;
          this.links.push(source);
        }
        packet.sources.push(record);
        ids.push(id);
      } else {
        ids.push('');
      }
    });
    if (packet.sources.length) {
      const summary = searchSpans(result.summary, batch).map((span: SearchSpan): string => {
        if (span.source >= 0) {
          return ids[span.source] ? '[' + ids[span.source] + ']' : '';
        }
        return span.text.replace(/\[S\d+\]/g, '').replace(/https?:\/\/[^\s)）】]+/gi, '[网页]');
      }).join('');
      packet.summary = summary.slice(0, 4800);
      while (packet.summary && tokenEstimate(JSON.stringify(packet)) > 2000) {
        packet.summary = packet.summary.slice(0, Math.floor(packet.summary.length * 0.9));
      }
      packet.summary = packet.summary.replace(/[\ud800-\udbff]$/, '');
    }
    return JSON.stringify(packet);
  }

  result(text: string, elapsed: number, interrupted: boolean): SearchInfo {
    const info = this.info;
    info.interrupted = interrupted;
    info.elapsedMs = elapsed;
    info.at = Date.now();
    let offset = 0;
    // Skip literal source examples inside code and math.
    formulaPieces(text).forEach((part: FormulaPiece) => {
      if (part.kind === 'text') {
        const pattern = /\[S([1-9]\d?)\](?!\()/g;
        let m = pattern.exec(part.text);
        while (m && info.citations.length < 60) {
          const link = this.links[Number(m[1]) - 1];
          if (link) {
            if (!link.cited) {
              link.cited = true;
              info.sources.push(link);
            }
            const cite = new Citation();
            cite.start = offset + m.index;
            cite.end = cite.start + m[0].length;
            cite.source = info.sources.indexOf(link);
            info.citations.push(cite);
          }
          m = pattern.exec(part.text);
        }
      }
      offset += (part.raw || part.text).length;
    });
    info.sources = info.sources.concat(this.links.filter((link: SourceLink): boolean => !link.cited));
    return info;
  }
}
