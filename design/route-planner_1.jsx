import { useState, useCallback, useMemo, useRef } from "react";

const DEFAULT_DEPOT = { id: 0, x: 400, y: 380, name: "Depot / Lager", demand: 0, timeStart: 6, timeEnd: 22, lat: null, lon: null };
const TRUCK_CAPACITY = 2000; // kg

function generateCustomers(count) {
  const names = ["Müller","Schmidt","Schneider","Fischer","Weber","Meyer","Wagner","Becker","Schulz","Hoffmann"];
  const streets = ["Hauptstr.","Bahnhofstr.","Kirchstr.","Gartenstr.","Schulstr."];
  const customers = [];
  for (let i = 1; i <= count; i++) {
    const angle = Math.random() * Math.PI * 2, d = 40 + Math.random() * 320;
    const x = DEFAULT_DEPOT.x + Math.cos(angle) * d * (0.9 + Math.random() * 0.2);
    const y = DEFAULT_DEPOT.y + Math.sin(angle) * d * (0.7 + Math.random() * 0.3);
    const ts = 7 + Math.floor(Math.random() * 6);
    customers.push({
      id: i, x: Math.max(20, Math.min(780, x)), y: Math.max(20, Math.min(740, y)),
      name: `${names[i % names.length]} ${streets[i % streets.length]} ${Math.floor(Math.random() * 120) + 1}`,
      demand: (Math.floor(Math.random() * 196) + 4) * 10,
      timeStart: ts, timeEnd: ts + 2 + Math.floor(Math.random() * 6),
    });
  }
  return customers;
}

function eucDist(a, b) { return Math.sqrt((a.x - b.x) ** 2 + (a.y - b.y) ** 2); }

// Robust number parser for general values (demand, etc.)
function parseNum(v) {
  if (v == null || v === "") return NaN;
  const s = String(v).trim().replace(/^["']|["']$/g, "");
  const lastComma = s.lastIndexOf(",");
  const lastDot = s.lastIndexOf(".");
  let cleaned;
  if (lastComma > lastDot) {
    cleaned = s.replace(/\./g, "").replace(",", ".");
  } else {
    cleaned = s.replace(/,/g, "");
  }
  return parseFloat(cleaned);
}

// Smart coordinate parser: fixes Excel-mangled values like "52.640.911" → 52.640911
// Also handles: "522.804"→52.2804, "5.305.794"→53.05794, "971.952"→9.71952, "8.058"→8.058
function parseCoord(v) {
  if (v == null || v === "") return NaN;
  const s = String(v).trim().replace(/^["']|["']$/g, "");

  // Step 1: Simple parse — if only 1 dot (or comma) and result is a valid coord, use it
  const dotCount = (s.match(/\./g) || []).length;
  const commaCount = (s.match(/,/g) || []).length;
  if (dotCount <= 1 && commaCount <= 1) {
    const plain = parseFloat(s.replace(",", "."));
    if (!isNaN(plain) && Math.abs(plain) <= 180) return plain;
  }

  // Step 2: Corrupted value (multiple dots, or single-dot but out of range)
  // Strip ALL separators → pure digit string
  const neg = s.startsWith("-");
  const digits = s.replace(/[^0-9]/g, "");
  if (!/^\d{3,}$/.test(digits)) return NaN;

  // Try placing decimal after position 1 and position 2
  const c1 = parseFloat(digits.slice(0, 1) + "." + digits.slice(1));  // e.g. 9.221763
  const c2 = parseFloat(digits.slice(0, 2) + "." + digits.slice(2));  // e.g. 52.640911
  const inRange = (x) => !isNaN(x) && x >= 1 && x <= 60;  // typical coord range
  const valid = (x) => !isNaN(x) && Math.abs(x) <= 180;

  let result;
  const r1 = inRange(c1), r2 = inRange(c2);
  if (r2 && !r1) result = c2;       // only pos2 in [1,60] → use it
  else if (r1 && !r2) result = c1;  // only pos1 in [1,60] → use it
  else if (r1 && r2) result = c2;   // both valid → prefer pos2 (lat like 52.xx > 5.xx)
  else if (valid(c2)) result = c2;  // fallback: anything ≤ 180
  else if (valid(c1)) result = c1;
  else result = NaN;

  return neg ? -result : result;
}

function projectToCanvas(customers, depot) {
  if (!customers.length) return { customers: [], depot };
  // Filter to customers with valid numeric lat/lon
  const valid = customers.filter(c => c.lat != null && c.lon != null && !isNaN(c.lat) && !isNaN(c.lon) && isFinite(c.lat) && isFinite(c.lon));
  if (valid.length === 0) return { customers, depot };

  const allLats = valid.map(c => c.lat).concat(depot.lat != null && !isNaN(depot.lat) ? [depot.lat] : []);
  const allLons = valid.map(c => c.lon).concat(depot.lon != null && !isNaN(depot.lon) ? [depot.lon] : []);
  const minLat = Math.min(...allLats), maxLat = Math.max(...allLats);
  const minLon = Math.min(...allLons), maxLon = Math.max(...allLons);
  const pad = 60, w = 800 - pad * 2, h = 760 - pad * 2;
  const latR = maxLat - minLat || 0.01, lonR = maxLon - minLon || 0.01;
  const scale = Math.min(w / lonR, h / latR);
  const proj = (lat, lon) => ({ x: pad + (lon - minLon) * scale + (w - lonR * scale) / 2, y: pad + (maxLat - lat) * scale + (h - latR * scale) / 2 });

  const pc = customers.map(c => {
    if (c.lat != null && c.lon != null && !isNaN(c.lat) && !isNaN(c.lon)) {
      return { ...c, ...proj(c.lat, c.lon) };
    }
    // Invalid coord: random placement
    const a = Math.random() * Math.PI * 2, d = 40 + Math.random() * 200;
    return { ...c, x: 400 + Math.cos(a) * d, y: 380 + Math.sin(a) * d };
  });

  let pd = depot;
  if (depot.lat != null && depot.lon != null && !isNaN(depot.lat) && !isNaN(depot.lon)) {
    pd = { ...depot, ...proj(depot.lat, depot.lon) };
  } else {
    const cx = pc.reduce((s, c) => s + c.x, 0) / pc.length;
    const cy = pc.reduce((s, c) => s + c.y, 0) / pc.length;
    pd = { ...depot, x: cx, y: cy };
  }
  return { customers: pc, depot: pd };
}

function parseCSV(text) {
  const lines = text.split(/\r?\n/).filter(l => l.trim());
  if (lines.length < 2) return { headers: [], rows: [] };
  const sep = lines[0].includes(";") ? ";" : ",";
  const headers = lines[0].split(sep).map(h => h.trim().replace(/^["']|["']$/g, ""));
  const rows = lines.slice(1).map(line => {
    const vals = []; let cur = "", inQ = false;
    for (const ch of line) { if (ch === '"') inQ = !inQ; else if (ch === sep && !inQ) { vals.push(cur.trim()); cur = ""; } else cur += ch; }
    vals.push(cur.trim()); return vals;
  }).filter(r => r.some(v => v));
  return { headers, rows };
}

const SAMPLE_CSV = `name;lat;lon;duenger_kg;zeitfenster_von;zeitfenster_bis
"Gartenbau Müller";52.3412;9.7747;500;7;12
"Landhandel Schmidt";52.2898;10.5201;1200;9;14
"Raiffeisen Schneider";52.1456;9.9690;80;8;18
"Biohof Fischer";52.3378;9.8855;300;6;11
"Agrar-Service Weber";52.3490;9.7620;150;7;20`;

const KNOWN_MAPPINGS = {
  name: ["name","kunde","kundenname","customer","bezeichnung","firma","company","adresse","address"],
  lat: ["lat","latitude","breitengrad"],
  lon: ["lon","lng","longitude","längengrad","laengengrad"],
  demand: ["demand","bedarf","menge","quantity","gewicht","weight","load","ladung","duenger_kg","duenger","kg","gewicht_kg","menge_kg","liefermenge"],
  timeStart: ["zeitfenster_von","time_start","von","start","open","fenster_von"],
  timeEnd: ["zeitfenster_bis","time_end","bis","end","close","fenster_bis"],
};

function autoMapColumns(headers) {
  const mapping = { name: -1, lat: -1, lon: -1, demand: -1, timeStart: -1, timeEnd: -1 };
  const lower = headers.map(h => h.toLowerCase().replace(/[^a-zäöü0-9_]/g, ""));
  for (const [field, aliases] of Object.entries(KNOWN_MAPPINGS)) {
    const idx = lower.findIndex(h => aliases.includes(h));
    if (idx !== -1) mapping[field] = idx;
  }
  return mapping;
}

// ─── VRP SOLVER: Multi-stop tours, 2t capacity, grouped into days ───
function solveVRP(customers, depot, config) {
  const { maxDriveMinutes, maxToursPerDay } = config;
  const maxDriveDist = maxDriveMinutes * 3;
  const unvisited = new Set(customers.map(c => c.id));
  const allTours = [];
  let tourIdx = 0;

  // Sector-sweep seeding
  const sorted = [...customers].sort((a, b) =>
    Math.atan2(a.y - depot.y, a.x - depot.x) - Math.atan2(b.y - depot.y, b.x - depot.x)
  );
  const seeds = [];
  const sectorCount = Math.ceil(customers.length / 12);
  const sectorSize = sorted.length / sectorCount;
  for (let i = 0; i < sectorCount; i++) {
    const idx = Math.min(Math.floor(i * sectorSize), sorted.length - 1);
    if (unvisited.has(sorted[idx].id)) seeds.push(sorted[idx].id);
  }

  while (unvisited.size > 0) {
    let route = [depot], load = 0, driveDist = 0, currentTime = 6;

    // Seed
    const seedId = seeds.find(s => unvisited.has(s)) || unvisited.values().next().value;
    const seedC = customers.find(c => c.id === seedId);
    if (seedC) {
      route.push(seedC); unvisited.delete(seedId);
      load += seedC.demand; driveDist += eucDist(depot, seedC);
      currentTime = Math.max(currentTime + driveDist / 3 * 0.16, seedC.timeStart);
    }

    // Greedy nearest-neighbor with capacity + time window check
    let improved = true;
    while (improved) {
      improved = false; let bestNext = null, bestScore = Infinity;
      const cur = route[route.length - 1];
      for (const cid of unvisited) {
        const c = customers.find(cu => cu.id === cid);
        if (load + c.demand > TRUCK_CAPACITY) continue; // <-- 2t limit
        const d = eucDist(cur, c), retD = eucDist(c, depot);
        if (driveDist + d + retD > maxDriveDist) continue;
        const arr = currentTime + d / 3 * 0.16;
        if (arr > c.timeEnd) continue;
        const score = d + Math.max(0, c.timeStart - arr) * 5;
        if (score < bestScore) { bestScore = score; bestNext = c; }
      }
      if (bestNext) {
        const d = eucDist(cur, bestNext);
        driveDist += d;
        currentTime = Math.max(currentTime + d / 3 * 0.16, bestNext.timeStart) + 0.15;
        load += bestNext.demand;
        route.push(bestNext); unvisited.delete(bestNext.id); improved = true;
      }
    }
    route.push(depot);
    allTours.push({
      id: tourIdx++, stops: route,
      totalDist: route.reduce((s, p, i) => i === 0 ? 0 : s + eucDist(route[i - 1], p), 0),
      totalLoad: load, stopCount: route.length - 2,
    });
  }

  // Group tours into days
  const days = [];
  let dayBuf = [];
  for (const t of allTours) {
    dayBuf.push(t);
    if (dayBuf.length >= maxToursPerDay) {
      days.push({ day: days.length + 1, tours: dayBuf }); dayBuf = [];
    }
  }
  if (dayBuf.length) days.push({ day: days.length + 1, tours: dayBuf });

  return { allTours, days };
}

const COLORS = [
  "#E63946","#457B9D","#2A9D8F","#E9C46A","#F4A261",
  "#6A4C93","#1982C4","#8AC926","#FF595E","#6A994E",
  "#BC4749","#5F0F40","#0B6E4F","#FA8334","#3D5A80",
  "#EE6C4D","#293241","#06D6A0","#118AB2","#073B4C",
];
const DAY_COLORS = ["#F4A261","#E63946","#457B9D","#2A9D8F","#6A4C93","#1982C4","#8AC926","#FF595E","#6A994E","#BC4749"];

const Btn = ({ children, active, color, ...props }) => (
  <button {...props} style={{
    padding: "7px 14px", borderRadius: 4,
    border: `1px solid ${active ? (color || "#E63946") : "#2A3040"}`,
    background: active ? `${color || "#E63946"}20` : "transparent",
    color: active ? (color || "#E63946") : "#5A6274",
    fontSize: 10, cursor: "pointer", fontFamily: "inherit",
    letterSpacing: 1, textTransform: "uppercase", fontWeight: active ? 700 : 400,
    ...props.style,
  }}>{children}</button>
);

const fmtKg = v => v >= 1000 ? `${(v / 1000).toFixed(v % 1000 === 0 ? 0 : 1)} t` : `${v} kg`;

export default function RoutePlanner() {
  const [customerCount, setCustomerCount] = useState(40);
  const [maxDriveMinutes, setMaxDriveMinutes] = useState(480);
  const [maxToursPerDay, setMaxToursPerDay] = useState(4);
  const [customers, setCustomers] = useState(() => generateCustomers(40));
  const [depot, setDepot] = useState(DEFAULT_DEPOT);
  const [allTours, setAllTours] = useState([]);
  const [days, setDays] = useState([]);
  const [selectedDay, setSelectedDay] = useState(null);
  const [selectedTour, setSelectedTour] = useState(null);
  const [hoveredStop, setHoveredStop] = useState(null);
  const [isOptimizing, setIsOptimizing] = useState(false);
  const [hasOptimized, setHasOptimized] = useState(false);
  const [viewMode, setViewMode] = useState("map");
  const [dataSource, setDataSource] = useState("generated");

  const [showImport, setShowImport] = useState(false);
  const [csvData, setCsvData] = useState(null);
  const [colMapping, setColMapping] = useState({ name: -1, lat: -1, lon: -1, demand: -1, timeStart: -1, timeEnd: -1 });
  const [importError, setImportError] = useState(null);
  const [dragOver, setDragOver] = useState(false);
  const fileRef = useRef(null);

  const regenerate = useCallback(() => {
    setCustomers(generateCustomers(customerCount));
    setAllTours([]); setDays([]); setSelectedDay(null); setSelectedTour(null);
    setHasOptimized(false); setDataSource("generated"); setDepot(DEFAULT_DEPOT);
  }, [customerCount]);

  const optimize = useCallback(() => {
    setIsOptimizing(true); setSelectedDay(null); setSelectedTour(null);
    setTimeout(() => {
      const { allTours: t, days: d } = solveVRP(customers, depot, { maxDriveMinutes, maxToursPerDay });
      setAllTours(t); setDays(d); setIsOptimizing(false); setHasOptimized(true);
    }, 300);
  }, [customers, depot, maxDriveMinutes, maxToursPerDay]);

  const handleFile = useCallback((file) => {
    if (!file) return; setImportError(null);
    const reader = new FileReader();
    reader.onload = (e) => {
      try {
        const { headers, rows } = parseCSV(e.target.result);
        if (!headers.length) throw new Error("Keine Spaltenüberschriften");
        if (!rows.length) throw new Error("Keine Datenzeilen");
        setCsvData({ headers, rows, fileName: file.name }); setColMapping(autoMapColumns(headers));
      } catch (err) { setImportError(err.message); }
    };
    reader.readAsText(file, "utf-8");
  }, []);

  const applyImport = useCallback(() => {
    if (!csvData) return;
    const m = colMapping, hasCoords = m.lat >= 0 && m.lon >= 0;
    const imported = csvData.rows.map((row, i) => ({
      id: i + 1,
      name: m.name >= 0 ? row[m.name] || `Kunde ${i + 1}` : `Kunde ${i + 1}`,
      lat: hasCoords ? parseCoord(row[m.lat]) : null, lon: hasCoords ? parseCoord(row[m.lon]) : null,
      demand: Math.min(TRUCK_CAPACITY, m.demand >= 0 ? (parseNum(row[m.demand]) || 100) : 100),
      timeStart: m.timeStart >= 0 ? (parseInt(row[m.timeStart]) || 7) : 7,
      timeEnd: m.timeEnd >= 0 ? (parseInt(row[m.timeEnd]) || 18) : 18,
      x: 0, y: 0,
    }));
    if (!hasCoords) {
      imported.forEach(c => { const a = Math.random() * Math.PI * 2, d = 40 + Math.random() * 320; c.x = Math.max(20, Math.min(780, DEFAULT_DEPOT.x + Math.cos(a) * d)); c.y = Math.max(20, Math.min(740, DEFAULT_DEPOT.y + Math.sin(a) * d)); });
      setCustomers(imported); setDepot(DEFAULT_DEPOT);
    } else {
      const { customers: proj, depot: projD } = projectToCanvas(imported, depot.lat != null ? depot : { ...DEFAULT_DEPOT, lat: imported[0].lat, lon: imported[0].lon });
      setCustomers(proj); setDepot(projD);
    }
    setDataSource("csv"); setAllTours([]); setDays([]); setSelectedDay(null); setSelectedTour(null);
    setHasOptimized(false); setShowImport(false); setCsvData(null); setCustomerCount(imported.length);
  }, [csvData, colMapping, depot]);

  const downloadSample = () => {
    const blob = new Blob([SAMPLE_CSV], { type: "text/csv;charset=utf-8" }); const url = URL.createObjectURL(blob);
    const a = document.createElement("a"); a.href = url; a.download = "kunden_beispiel.csv"; a.click(); URL.revokeObjectURL(url);
  };

  const stats = useMemo(() => {
    if (!allTours.length) return null;
    return {
      totalDays: days.length, totalTours: allTours.length,
      totalStops: allTours.reduce((s, t) => s + t.stopCount, 0),
      totalLoad: allTours.reduce((s, t) => s + t.totalLoad, 0),
      avgStops: (allTours.reduce((s, t) => s + t.stopCount, 0) / allTours.length).toFixed(1),
      avgLoad: Math.round(allTours.reduce((s, t) => s + t.totalLoad, 0) / allTours.length),
    };
  }, [allTours, days]);

  // Filter what's visible
  const visibleTours = useMemo(() => {
    if (selectedTour !== null) return allTours.filter(t => t.id === selectedTour);
    if (selectedDay !== null) { const d = days.find(d => d.day === selectedDay); return d ? d.tours : allTours; }
    return allTours;
  }, [allTours, days, selectedDay, selectedTour]);

  const fontBase = "'JetBrains Mono', 'IBM Plex Mono', 'Fira Code', monospace";
  const lbl = { fontSize: 10, color: "#7A8294", display: "block", marginBottom: 4 };
  const secTitle = { fontSize: 9, color: "#5A6274", letterSpacing: 2, textTransform: "uppercase", marginBottom: 10 };

  return (
    <div style={{ fontFamily: fontBase, background: "#0C0F14", color: "#C8CDD8", height: "100vh", display: "flex", flexDirection: "column", overflow: "hidden" }}>

      {/* HEADER */}
      <div style={{ background: "linear-gradient(135deg, #131720 0%, #1A1F2E 100%)", borderBottom: "1px solid #2A3040", padding: "10px 20px", display: "flex", alignItems: "center", justifyContent: "space-between", flexShrink: 0 }}>
        <div style={{ display: "flex", alignItems: "center", gap: 12 }}>
          <div style={{ width: 32, height: 32, borderRadius: 6, background: "linear-gradient(135deg, #E63946, #F4A261)", display: "flex", alignItems: "center", justifyContent: "center", fontSize: 16, fontWeight: 800, color: "#fff" }}>R</div>
          <div>
            <div style={{ fontSize: 14, fontWeight: 700, color: "#F0F2F5", letterSpacing: 1 }}>DÜNGER-LIEFERPLANER</div>
            <div style={{ fontSize: 9, color: "#5A6274", letterSpacing: 2, textTransform: "uppercase" }}>
              Multi-Stopp · LKW max {fmtKg(TRUCK_CAPACITY)} · {customers.length} Kunden
              {days.length > 0 && ` · ${days.length} Tage · ${allTours.length} Touren`}
            </div>
          </div>
        </div>
        <div style={{ display: "flex", gap: 6 }}>
          <Btn active={showImport} color="#2A9D8F" onClick={() => setShowImport(!showImport)}>CSV Import</Btn>
          <Btn active={viewMode === "map"} onClick={() => setViewMode("map")}>Karte</Btn>
          <Btn active={viewMode === "list"} onClick={() => setViewMode("list")}>Tagesplan</Btn>
        </div>
      </div>

      {/* CSV IMPORT */}
      {showImport && (
        <div style={{ background: "#111520", borderBottom: "1px solid #2A3040", padding: 20, flexShrink: 0, maxHeight: "50vh", overflowY: "auto" }}>
          <div style={{ display: "flex", justifyContent: "space-between", alignItems: "center", marginBottom: 16 }}>
            <div style={{ ...secTitle, marginBottom: 0 }}>CSV-Datei importieren</div>
            <button onClick={downloadSample} style={{ background: "none", border: "1px solid #2A3040", borderRadius: 4, color: "#457B9D", fontSize: 9, padding: "4px 12px", cursor: "pointer", fontFamily: fontBase }}>Beispiel-CSV</button>
          </div>
          {!csvData ? (
            <div onDragOver={e => { e.preventDefault(); setDragOver(true); }} onDragLeave={() => setDragOver(false)}
              onDrop={e => { e.preventDefault(); setDragOver(false); handleFile(e.dataTransfer.files[0]); }}
              onClick={() => fileRef.current?.click()}
              style={{ border: `2px dashed ${dragOver ? "#2A9D8F" : "#2A3040"}`, borderRadius: 8, padding: "32px 20px", textAlign: "center", cursor: "pointer", background: dragOver ? "#2A9D8F08" : "transparent" }}>
              <input ref={fileRef} type="file" accept=".csv,.tsv,.txt" style={{ display: "none" }} onChange={e => handleFile(e.target.files[0])} />
              <div style={{ fontSize: 12, color: "#7A8294", marginBottom: 4 }}>CSV-Datei hierher ziehen oder klicken</div>
              <div style={{ fontSize: 9, color: "#3A4254" }}>duenger_kg wird automatisch erkannt</div>
            </div>
          ) : (
            <div>
              <div style={{ display: "flex", justifyContent: "space-between", alignItems: "center", marginBottom: 12 }}>
                <div style={{ fontSize: 11 }}><span style={{ color: "#2A9D8F", fontWeight: 700 }}>{csvData.fileName}</span> — {csvData.rows.length} Zeilen</div>
                <button onClick={() => setCsvData(null)} style={{ background: "none", border: "1px solid #2A3040", borderRadius: 4, color: "#E63946", fontSize: 9, padding: "3px 10px", cursor: "pointer", fontFamily: fontBase }}>Andere Datei</button>
              </div>
              <div style={secTitle}>Spalten-Zuordnung</div>
              <div style={{ display: "grid", gridTemplateColumns: "1fr 1fr 1fr", gap: 10, marginBottom: 16 }}>
                {[{ key: "name", label: "Kundenname" },{ key: "lat", label: "Breitengrad" },{ key: "lon", label: "Längengrad" },{ key: "demand", label: "Dünger (kg)" },{ key: "timeStart", label: "Zeitfenster Von" },{ key: "timeEnd", label: "Zeitfenster Bis" }].map(f => (
                  <div key={f.key}>
                    <div style={{ fontSize: 9, color: "#5A6274", marginBottom: 3 }}>{f.label}</div>
                    <select value={colMapping[f.key]} onChange={e => setColMapping(p => ({ ...p, [f.key]: +e.target.value }))}
                      style={{ width: "100%", padding: "5px 8px", borderRadius: 4, border: `1px solid ${colMapping[f.key] >= 0 ? "#2A9D8F" : "#2A3040"}`, background: "#1A1F2E", color: colMapping[f.key] >= 0 ? "#C8CDD8" : "#5A6274", fontSize: 10, fontFamily: fontBase }}>
                      <option value={-1}>— nicht zugeordnet —</option>
                      {csvData.headers.map((h, i) => <option key={i} value={i}>{h}</option>)}
                    </select>
                  </div>
                ))}
              </div>
              <div style={secTitle}>Vorschau</div>
              <div style={{ overflowX: "auto", marginBottom: 16 }}>
                <table style={{ width: "100%", borderCollapse: "collapse", fontSize: 10 }}>
                  <thead><tr>{csvData.headers.map((h, i) => {
                    const mapped = Object.entries(colMapping).find(([, v]) => v === i);
                    return <th key={i} style={{ textAlign: "left", padding: "5px 8px", borderBottom: "1px solid #2A3040", color: mapped ? "#2A9D8F" : "#5A6274", fontWeight: mapped ? 700 : 400, fontSize: 9, whiteSpace: "nowrap" }}>{h}{mapped && <span style={{ color: "#2A9D8F80", marginLeft: 4 }}>({mapped[0]})</span>}</th>;
                  })}</tr></thead>
                  <tbody>{csvData.rows.slice(0, 5).map((row, ri) => (
                    <tr key={ri}>{row.map((val, ci) => <td key={ci} style={{ padding: "4px 8px", borderBottom: "1px solid #1A1F2E", color: "#7A8294", maxWidth: 140, overflow: "hidden", textOverflow: "ellipsis", whiteSpace: "nowrap" }}>{val}</td>)}</tr>
                  ))}</tbody>
                </table>
              </div>
              <div style={{ display: "flex", gap: 10, justifyContent: "flex-end" }}>
                <button onClick={() => { setShowImport(false); setCsvData(null); }} style={{ padding: "8px 20px", borderRadius: 4, border: "1px solid #2A3040", background: "transparent", color: "#5A6274", fontSize: 10, cursor: "pointer", fontFamily: fontBase }}>Abbrechen</button>
                <button onClick={applyImport} style={{ padding: "8px 24px", borderRadius: 4, border: "none", background: "linear-gradient(135deg, #2A9D8F, #457B9D)", color: "#fff", fontSize: 10, cursor: "pointer", fontFamily: fontBase, fontWeight: 700 }}>{csvData.rows.length} Kunden importieren</button>
              </div>
            </div>
          )}
          {importError && <div style={{ background: "#E6394620", border: "1px solid #E63946", borderRadius: 6, padding: "8px 14px", marginTop: 12, fontSize: 11, color: "#E63946" }}>{importError}</div>}
        </div>
      )}

      <div style={{ display: "flex", flex: 1, overflow: "hidden" }}>
        {/* SIDEBAR */}
        <div style={{ width: 300, flexShrink: 0, background: "#111520", borderRight: "1px solid #2A3040", display: "flex", flexDirection: "column", overflow: "hidden" }}>
          <div style={{ padding: 16, borderBottom: "1px solid #1E2536" }}>
            <div style={secTitle}>Konfiguration</div>
            {dataSource === "generated" && <>
              <label style={lbl}>Kunden: {customerCount}</label>
              <input type="range" min={10} max={200} value={customerCount} onChange={e => setCustomerCount(+e.target.value)} style={{ width: "100%", accentColor: "#E63946", marginBottom: 10 }} />
            </>}

            <div style={{ background: "#1A1F2E", borderRadius: 6, padding: "8px 12px", marginBottom: 12, border: "1px solid #2A3040" }}>
              <div style={{ fontSize: 10, color: "#E63946", fontWeight: 700 }}>LKW-Kapazität: {fmtKg(TRUCK_CAPACITY)}</div>
              <div style={{ fontSize: 9, color: "#5A6274", marginTop: 2 }}>Mehrere Kunden pro Tour, bis 2t voll</div>
            </div>

            <label style={lbl}>Max. Fahrzeit/Tour: {maxDriveMinutes} Min. ({(maxDriveMinutes / 60).toFixed(1)}h)</label>
            <input type="range" min={60} max={720} step={30} value={maxDriveMinutes} onChange={e => setMaxDriveMinutes(+e.target.value)} style={{ width: "100%", accentColor: "#2A9D8F", marginBottom: 10 }} />

            <label style={lbl}>Max. Touren pro Tag: {maxToursPerDay}</label>
            <input type="range" min={1} max={10} value={maxToursPerDay} onChange={e => setMaxToursPerDay(+e.target.value)} style={{ width: "100%", accentColor: "#F4A261", marginBottom: 14 }} />

            <div style={{ display: "flex", gap: 8 }}>
              {dataSource === "generated" && <button onClick={regenerate} style={{ flex: 1, padding: "8px 0", borderRadius: 4, border: "1px solid #2A3040", background: "#1A1F2E", color: "#7A8294", fontSize: 10, cursor: "pointer", fontFamily: fontBase, letterSpacing: 1, textTransform: "uppercase" }}>Neu</button>}
              <button onClick={optimize} disabled={isOptimizing} style={{
                flex: 1, padding: "8px 0", borderRadius: 4, border: "none",
                background: isOptimizing ? "#E6394660" : "linear-gradient(135deg, #E63946, #F4A261)",
                color: "#fff", fontSize: 10, cursor: isOptimizing ? "wait" : "pointer", fontFamily: fontBase, letterSpacing: 1, textTransform: "uppercase", fontWeight: 700,
              }}>{isOptimizing ? "Berechne..." : "Planen"}</button>
            </div>
            {dataSource === "csv" && <button onClick={() => { setShowImport(true); setCsvData(null); }} style={{ width: "100%", marginTop: 8, padding: "6px 0", borderRadius: 4, border: "1px dashed #2A9D8F40", background: "transparent", color: "#2A9D8F", fontSize: 9, cursor: "pointer", fontFamily: fontBase }}>Neue CSV importieren</button>}
          </div>

          {/* Stats */}
          {stats && (
            <div style={{ padding: 16, borderBottom: "1px solid #1E2536" }}>
              <div style={secTitle}>Ergebnis</div>
              <div style={{ display: "grid", gridTemplateColumns: "1fr 1fr", gap: 8 }}>
                {[
                  { l: "Arbeitstage", v: stats.totalDays, c: "#F4A261" },
                  { l: "Touren gesamt", v: stats.totalTours, c: "#E63946" },
                  { l: "Ø Stopps/Tour", v: stats.avgStops, c: "#457B9D" },
                  { l: "Ø Beladung", v: fmtKg(stats.avgLoad), c: "#2A9D8F" },
                  { l: "Gesamt", v: fmtKg(stats.totalLoad), c: "#E9C46A" },
                  { l: "Kunden", v: stats.totalStops, c: "#6A4C93" },
                ].map(s => (
                  <div key={s.l} style={{ background: "#1A1F2E", borderRadius: 6, padding: "7px 10px", borderLeft: `3px solid ${s.c}` }}>
                    <div style={{ fontSize: 14, fontWeight: 800, color: s.c }}>{s.v}</div>
                    <div style={{ fontSize: 7, color: "#5A6274", letterSpacing: 1, textTransform: "uppercase" }}>{s.l}</div>
                  </div>
                ))}
              </div>
            </div>
          )}

          {/* Day / Tour List */}
          <div style={{ flex: 1, overflowY: "auto", padding: "12px 16px" }}>
            {days.length === 0 && <div style={{ fontSize: 11, color: "#3A4254", padding: "20px 0", textAlign: "center" }}>{hasOptimized ? "Keine Touren" : "Klicke 'Planen'"}</div>}
            {days.map(day => {
              const isSelDay = selectedDay === day.day;
              const dayColor = DAY_COLORS[(day.day - 1) % DAY_COLORS.length];
              const dayLoad = day.tours.reduce((s, t) => s + t.totalLoad, 0);
              const dayStops = day.tours.reduce((s, t) => s + t.stopCount, 0);
              return (
                <div key={day.day} style={{ marginBottom: 6 }}>
                  <button onClick={() => { setSelectedDay(isSelDay ? null : day.day); setSelectedTour(null); }}
                    style={{ display: "block", width: "100%", textAlign: "left", padding: "7px 10px", borderRadius: 5, border: isSelDay ? `1px solid ${dayColor}` : "1px solid #1E2536", background: isSelDay ? `${dayColor}15` : "#151A26", cursor: "pointer", fontFamily: fontBase }}>
                    <div style={{ display: "flex", alignItems: "center", justifyContent: "space-between" }}>
                      <div style={{ display: "flex", alignItems: "center", gap: 8 }}>
                        <div style={{ width: 10, height: 10, borderRadius: 2, background: dayColor }} />
                        <span style={{ fontSize: 11, fontWeight: 700, color: isSelDay ? dayColor : "#C8CDD8" }}>Tag {day.day}</span>
                      </div>
                      <span style={{ fontSize: 9, color: "#5A6274" }}>{day.tours.length}× · {dayStops} Kd. · {fmtKg(dayLoad)}</span>
                    </div>
                  </button>
                  {(isSelDay || selectedDay === null) && day.tours.map(t => (
                    <button key={t.id} onClick={() => setSelectedTour(selectedTour === t.id ? null : t.id)}
                      style={{ display: "block", width: "100%", textAlign: "left", padding: "5px 10px 5px 22px", marginTop: 1, borderRadius: 4, border: selectedTour === t.id ? `1px solid ${COLORS[t.id % COLORS.length]}` : "1px solid transparent", background: selectedTour === t.id ? `${COLORS[t.id % COLORS.length]}15` : "transparent", cursor: "pointer", fontFamily: fontBase }}>
                      <div style={{ display: "flex", alignItems: "center", gap: 6 }}>
                        <div style={{ width: 7, height: 7, borderRadius: 2, background: COLORS[t.id % COLORS.length] }} />
                        <span style={{ fontSize: 10, color: "#C8CDD8" }}>Tour {t.id + 1}</span>
                        <span style={{ fontSize: 9, color: "#5A6274", marginLeft: "auto" }}>{t.stopCount} Kd. · {fmtKg(t.totalLoad)}</span>
                      </div>
                    </button>
                  ))}
                </div>
              );
            })}
          </div>
        </div>

        {/* MAIN AREA */}
        <div style={{ flex: 1, position: "relative", overflow: "hidden" }}>
          {viewMode === "map" ? (
            <svg viewBox="0 0 800 760" style={{ width: "100%", height: "100%", background: "radial-gradient(ellipse at center, #141924 0%, #0C0F14 100%)" }}>
              {Array.from({ length: 20 }).map((_, i) => <g key={i}><line x1={i * 40} y1={0} x2={i * 40} y2={760} stroke="#1A1F2E" strokeWidth={0.5} /><line x1={0} y1={i * 40} x2={800} y2={i * 40} stroke="#1A1F2E" strokeWidth={0.5} /></g>)}
              {visibleTours.map(t => {
                const color = COLORS[t.id % COLORS.length];
                const pts = t.stops.map(s => `${s.x},${s.y}`).join(" ");
                return (<g key={t.id}>
                  <polyline points={pts} fill="none" stroke={color} strokeWidth={selectedTour === t.id ? 2.5 : 1.5} strokeOpacity={selectedTour !== null && selectedTour !== t.id ? 0.15 : 0.7} strokeLinejoin="round" strokeLinecap="round" />
                  {t.stops.slice(0, -1).map((s, i) => { const n = t.stops[i + 1]; const mx = (s.x + n.x) / 2, my = (s.y + n.y) / 2; const a = Math.atan2(n.y - s.y, n.x - s.x) * 180 / Math.PI; return <polygon key={i} points="-4,-3 4,0 -4,3" transform={`translate(${mx},${my}) rotate(${a})`} fill={color} opacity={selectedTour !== null && selectedTour !== t.id ? 0.1 : 0.5} />; })}
                </g>);
              })}
              {customers.map(c => {
                const inTour = visibleTours.find(t => t.stops.some(s => s.id === c.id));
                const color = inTour ? COLORS[inTour.id % COLORS.length] : "#2A3040";
                const hov = hoveredStop === c.id;
                const dim = !inTour && visibleTours.length < allTours.length;
                const tipX = c.x > 560 ? c.x - 225 : c.x + 10;
                const tipY = c.y < 50 ? c.y + 10 : c.y - 34;
                return (<g key={c.id} onMouseEnter={() => setHoveredStop(c.id)} onMouseLeave={() => setHoveredStop(null)} style={{ cursor: "pointer" }}>
                  <circle cx={c.x} cy={c.y} r={hov ? 7 : 4} fill={color} opacity={dim ? 0.12 : 0.9} stroke={hov ? "#fff" : "none"} strokeWidth={1.5} />
                  {hov && <g><rect x={tipX} y={tipY} width={210} height={44} rx={4} fill="#1A1F2EEE" stroke="#2A3040" /><text x={tipX + 8} y={tipY + 16} fontSize={10} fill="#F0F2F5" fontFamily="inherit" fontWeight={600}>{c.name}</text><text x={tipX + 8} y={tipY + 30} fontSize={9} fill="#5A6274" fontFamily="inherit">{fmtKg(c.demand)} · {c.timeStart}:00–{c.timeEnd}:00</text></g>}
                </g>);
              })}
              <g><rect x={depot.x - 10} y={depot.y - 10} width={20} height={20} rx={3} fill="#E63946" stroke="#fff" strokeWidth={2} /><text x={depot.x} y={depot.y + 4} textAnchor="middle" fontSize={11} fill="#fff" fontWeight={800}>D</text><text x={depot.x} y={depot.y + 28} textAnchor="middle" fontSize={9} fill="#5A6274" fontFamily="inherit">DEPOT</text></g>
              <g transform="translate(16, 16)">
                <rect width={230} height={84} rx={6} fill="#111520DD" stroke="#2A3040" />
                <text x={12} y={18} fontSize={8} fill="#5A6274" letterSpacing={2} fontFamily="inherit">DÜNGER-LIEFERPLANER</text>
                <rect x={12} y={26} width={10} height={10} rx={2} fill="#E63946" /><text x={28} y={35} fontSize={9} fill="#7A8294" fontFamily="inherit">Depot · LKW max {fmtKg(TRUCK_CAPACITY)}</text>
                <circle cx={17} cy={49} r={4} fill="#457B9D" /><text x={28} y={52} fontSize={9} fill="#7A8294" fontFamily="inherit">Kunde (Farbe = Tour)</text>
                <text x={12} y={72} fontSize={8} fill="#3A4254" fontFamily="inherit">{selectedDay ? `Tag ${selectedDay}` : days.length > 0 ? `${days.length} Tage · ${allTours.length} Touren` : `${customers.length} Kunden`}</text>
              </g>
            </svg>
          ) : (
            <div style={{ overflow: "auto", height: "100%", padding: 20 }}>
              {days.length === 0 ? <div style={{ textAlign: "center", padding: 60, color: "#3A4254" }}>Noch nicht geplant.</div> :
                days.filter(d => selectedDay === null || d.day === selectedDay).map(day => {
                  const dayColor = DAY_COLORS[(day.day - 1) % DAY_COLORS.length];
                  return (
                    <div key={day.day} style={{ marginBottom: 24 }}>
                      <div style={{ fontSize: 13, fontWeight: 800, color: dayColor, marginBottom: 12, display: "flex", alignItems: "center", gap: 10 }}>
                        <span>Tag {day.day}</span>
                        <span style={{ fontSize: 9, color: "#5A6274", fontWeight: 400 }}>{day.tours.length} Touren · {day.tours.reduce((s, t) => s + t.stopCount, 0)} Kunden · {fmtKg(day.tours.reduce((s, t) => s + t.totalLoad, 0))}</span>
                      </div>
                      {day.tours.map(t => {
                        const color = COLORS[t.id % COLORS.length];
                        return (
                          <div key={t.id} style={{ marginBottom: 12, background: "#111520", borderRadius: 8, border: "1px solid #1E2536", overflow: "hidden" }}>
                            <div style={{ padding: "8px 16px", borderBottom: "1px solid #1E2536", display: "flex", alignItems: "center", gap: 10, background: `${color}10` }}>
                              <div style={{ width: 12, height: 12, borderRadius: 3, background: color }} />
                              <span style={{ fontWeight: 700, fontSize: 12, color: "#F0F2F5" }}>Tour {t.id + 1}</span>
                              <span style={{ fontSize: 10, color: "#5A6274" }}>{t.stopCount} Kunden · {fmtKg(t.totalLoad)} / {fmtKg(TRUCK_CAPACITY)}</span>
                              <span style={{ marginLeft: "auto", fontSize: 9, color: "#5A6274" }}>Auslastung: {Math.round(t.totalLoad / TRUCK_CAPACITY * 100)}%</span>
                            </div>
                            <div style={{ padding: "6px 16px" }}>
                              <table style={{ width: "100%", borderCollapse: "collapse", fontSize: 10 }}>
                                <thead><tr style={{ color: "#5A6274", textTransform: "uppercase", letterSpacing: 1 }}>
                                  <th style={{ textAlign: "left", padding: "4px 8px", fontWeight: 600, width: 30 }}>#</th>
                                  <th style={{ textAlign: "left", padding: "4px 8px", fontWeight: 600 }}>Kunde</th>
                                  <th style={{ textAlign: "right", padding: "4px 8px", fontWeight: 600 }}>kg</th>
                                  <th style={{ textAlign: "right", padding: "4px 8px", fontWeight: 600 }}>Kumuliert</th>
                                  <th style={{ textAlign: "right", padding: "4px 8px", fontWeight: 600 }}>Zeitfenster</th>
                                </tr></thead>
                                <tbody>{t.stops.slice(1, -1).reduce((acc, s, i) => {
                                  const cumul = acc.cumul + s.demand;
                                  acc.rows.push(
                                    <tr key={s.id} style={{ borderTop: "1px solid #1A1F2E" }}>
                                      <td style={{ padding: "5px 8px", color }}>{i + 1}</td>
                                      <td style={{ padding: "5px 8px", color: "#C8CDD8" }}>{s.name}</td>
                                      <td style={{ padding: "5px 8px", color: "#7A8294", textAlign: "right" }}>{fmtKg(s.demand)}</td>
                                      <td style={{ padding: "5px 8px", color: cumul > TRUCK_CAPACITY * 0.85 ? "#E63946" : "#5A6274", textAlign: "right", fontWeight: cumul > TRUCK_CAPACITY * 0.85 ? 700 : 400 }}>{fmtKg(cumul)}</td>
                                      <td style={{ padding: "5px 8px", color: "#5A6274", textAlign: "right" }}>{s.timeStart}:00–{s.timeEnd}:00</td>
                                    </tr>
                                  );
                                  acc.cumul = cumul;
                                  return acc;
                                }, { rows: [], cumul: 0 }).rows}</tbody>
                              </table>
                            </div>
                          </div>
                        );
                      })}
                    </div>
                  );
                })}
            </div>
          )}
          {!hasOptimized && viewMode === "map" && (
            <div style={{ position: "absolute", bottom: 20, left: "50%", transform: "translateX(-50%)", background: "#1A1F2EEE", border: "1px solid #2A3040", borderRadius: 8, padding: "12px 24px", fontSize: 11, color: "#5A6274", display: "flex", flexDirection: "column", alignItems: "center", gap: 4 }}>
              <div style={{ display: "flex", alignItems: "center", gap: 10 }}>
                <div style={{ width: 8, height: 8, borderRadius: "50%", background: "#E63946", animation: "pulse 2s infinite" }} />
                {customers.length} Kunden {dataSource === "csv" ? "importiert" : ""} — klicke <span style={{ color: "#F4A261", fontWeight: 700 }}>Planen</span>
              </div>
              {dataSource === "csv" && customers.length > 0 && customers[0].lat != null && (() => {
                const lats = customers.filter(c => c.lat && !isNaN(c.lat)).map(c => c.lat);
                const lons = customers.filter(c => c.lon && !isNaN(c.lon)).map(c => c.lon);
                if (!lats.length) return null;
                return <div style={{ fontSize: 9, color: "#3A4254" }}>
                  Lat: {Math.min(...lats).toFixed(4)}–{Math.max(...lats).toFixed(4)} · Lon: {Math.min(...lons).toFixed(4)}–{Math.max(...lons).toFixed(4)}
                </div>;
              })()}
            </div>
          )}
        </div>
      </div>

      <style>{`
        @keyframes pulse { 0%, 100% { opacity: 1; } 50% { opacity: 0.3; } }
        input[type="range"] { height: 4px; }
        select { outline: none; cursor: pointer; }
        ::-webkit-scrollbar { width: 6px; }
        ::-webkit-scrollbar-track { background: #0C0F14; }
        ::-webkit-scrollbar-thumb { background: #2A3040; border-radius: 3px; }
      `}</style>
    </div>
  );
}
