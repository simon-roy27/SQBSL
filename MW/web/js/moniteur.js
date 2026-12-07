'use strict';
(function () {
  const VERSION = '1.2.65';
  const REBOOT = 8;
  const BOOT = window.MONITEUR || { user: null, docs: '', bottin: [] };
  const IDS = BOOT.ids || '';
  const TITRE = BOOT.titre || 'Moniteur';
  const LIENS = BOOT.liens || [];
  const CONTACTS = BOOT.contacts || [];
  const LOGO_CLAIR = BOOT.logo ? 'data:image/png;base64,' + BOOT.logo : 'img/logo.png';

  // Logo du thème sombre : celui fourni (configuration ou img/logo-dark.png), sinon le lettrage noir du logo devient blanc.
  function blanchir(src) {
    return new Promise(res => {
      const im = new Image();
      im.onload = () => {
        try {
          const c = document.createElement('canvas');
          c.width = im.naturalWidth; c.height = im.naturalHeight;
          const g = c.getContext('2d');
          g.drawImage(im, 0, 0);
          const d = g.getImageData(0, 0, c.width, c.height), p = d.data;
          for (let i = 0; i < p.length; i += 4) {
            const mx = Math.max(p[i], p[i + 1], p[i + 2]), mn = Math.min(p[i], p[i + 1], p[i + 2]);
            if (mx < 110 && mx - mn < 40) { p[i] = p[i + 1] = p[i + 2] = 255; }
          }
          g.putImageData(d, 0, 0);
          res(c.toDataURL('image/png'));
        } catch (e) { res(src); }
      };
      im.onerror = () => res(src);
      im.src = src;
    });
  }
  function logoSombre() {
    const cible = document.querySelector('.logo-sombre');
    if (!cible) return;
    if (BOOT.logo_sombre) { cible.src = 'data:image/png;base64,' + BOOT.logo_sombre; return; }
    const essai = new Image();
    essai.onload = () => { cible.src = 'img/logo-dark.png'; };
    essai.onerror = () => { blanchir(LOGO_CLAIR).then(u => { cible.src = u; }); };
    essai.src = 'img/logo-dark.png';
  }
  const RAISONS = [[0, 'Présent'], [8, 'Pause'], [6, 'Investigation'], [5, 'Proximité'], [3, 'Réunion'], [4, 'Formation'], [7, 'En Mandat']];
  const CODES_418 = ['318', '416', '509', '712', '721', '722', '723', '724', '725', '727', '730', '731', '732', '734', '736', '739', '740', '749', '750', '775', '779', '785', '896'];
  const CODES_581 = ['246', '314', '456', '525', '624', '720', '824'];

  const $ = (s, r) => (r || document).querySelector(s);
  const $$ = (s, r) => Array.from((r || document).querySelectorAll(s));
  const esc = s => String(s == null ? '' : s).replace(/[&<>"']/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));
  const store = {
    get(k) { try { return localStorage.getItem(k); } catch (e) { return null; } },
    set(k, v) { try { localStorage.setItem(k, v); } catch (e) { } }
  };

  const VUE = ['files', 'agents'].includes(new URLSearchParams(location.search).get('vue')) ? new URLSearchParams(location.search).get('vue') : '';
  document.documentElement.classList.add('vue-' + (VUE || 'tout'));
  if (VUE) document.title = (BOOT.titre || 'Moniteur') + ' — ' +(VUE === 'files' ? 'Files' : 'Agents');
  const etat = { agent: {}, queues: [], agents: [], appel: null, derniere: '', sig: { q: '', a: '' } };

  function parseLien(html) {
    if (!html || html.indexOf('<a') < 0) return { texte: String(html == null ? '' : html), popup: null };
    const doc = new DOMParser().parseFromString(html, 'text/html');
    const a = doc.querySelector('a');
    const m = /callpopup\((\d+),'((?:[^'\\]|\\.)*)','((?:[^'\\]|\\.)*)','([^']*)'(?:,'([^']*)')?\)/.exec((a && a.getAttribute('onclick')) || '');
    return { texte: doc.body.textContent, popup: m ? { t: +m[1], nom: m[2], dest: m[3], type: m[4], src: m[5] || '' } : null };
  }

  function dateLocale(s) {
    const m = /^(\d+)-(\d+)-(\d+)[ T](\d+):(\d+):(\d+)/.exec(s || '');
    return m ? new Date(+m[1], m[2] - 1, +m[3], +m[4], +m[5], +m[6]).getTime() : NaN;
  }
  const deux = n => (n < 10 ? '0' : '') + n;
  function secondesDepuis(s) {
    const t = dateLocale(s);
    return isNaN(t) ? null : Math.max(0, Math.floor(Math.abs(Date.now() - t) / 1000));
  }
  function duree(sec) {
    const j = Math.floor(sec / 86400), h = Math.floor(sec / 3600) % 24, m = Math.floor(sec / 60) % 60, s = sec % 60;
    if (!h && !j) return deux(m) + ':' + deux(s);
    return (j ? j + ':' : '') + h + ':' + deux(m) + ':' + deux(s);
  }

  function validerDestination(d) {
    const ind = c => CODES_418.includes(c) || CODES_581.includes(c);
    if (d.length === 7) {
      const v = d.substr(0, 3);
      return CODES_418.includes(v) ? '418' + d : CODES_581.includes(v) ? '581' + d : '1418' + d;
    }
    if (d.length === 10) return ind(d.substr(3, 3)) ? d : '1' + d;
    if (d.length === 11 && ind(d.substr(4, 3))) return d.substr(1, 10);
    return d;
  }

  async function texte(url, opts) {
    const ctrl = new AbortController();
    const minuterie = setTimeout(() => ctrl.abort(), 8000);
    try {
      const r = await fetch(url, Object.assign({ cache: 'no-store', credentials: 'same-origin', signal: ctrl.signal }, opts));
      if (!r.ok) throw new Error(r.status);
      return await r.text();
    } finally { clearTimeout(minuterie); }
  }
  async function json(item, extra) {
    const t = await texte('queues.php?action=getcontentjson&item=' + item + (extra || ''));
    return JSON.parse(t);
  }
  function ids(url, opts) {
    if (!IDS) return Promise.reject(new Error('IDS'));
    return fetch(IDS + url, Object.assign({ mode: 'no-cors', credentials: 'include', cache: 'no-store' }, opts));
  }

  let toastTimer = null;
  function toast(msg, ms) {
    let t = $('.toast');
    if (!t) { t = document.createElement('div'); t.className = 'toast'; t.setAttribute('role', 'status'); document.body.appendChild(t); }
    t.textContent = msg;
    clearTimeout(toastTimer);
    toastTimer = setTimeout(() => t.remove(), ms || 2500);
  }

  function dialogue(titre, corps, boutons, opts) {
    opts = opts || {};
    const d = document.createElement('dialog');
    d.innerHTML = '<div class="titre">' + esc(titre) + '</div><div class="corps"></div><div class="pied"></div>';
    const c = $('.corps', d), p = $('.pied', d);
    if (typeof corps === 'string') c.innerHTML = corps; else c.appendChild(corps);
    const fermer = () => { d.close(); d.remove(); };
    (boutons || []).forEach(b => {
      const el = document.createElement('button');
      el.className = 'btn' + (b.sec ? ' sec' : '');
      el.textContent = b.texte;
      el.onclick = () => { if (b.action && b.action(d) === false) return; fermer(); };
      el.dataset.defaut = b.defaut ? '1' : '';
      p.appendChild(el);
    });
    d.addEventListener('cancel', e => { e.preventDefault(); fermer(); });
    d.addEventListener('keydown', e => {
      if (e.key === 'Enter' && e.target.tagName !== 'BUTTON' && !opts.sansEntree) { const b = $('button[data-defaut="1"]', d); if (b) { e.preventDefault(); b.click(); } }
    });
    document.body.appendChild(d);
    d.showModal();
    const focus = $(opts.focus || 'button[data-defaut="1"]', d) || $('button', d);
    if (focus) focus.focus();
    d.fermer = fermer;
    return d;
  }

  function confirmer(question, oui) {
    dialogue('Confirmation', '<p style="margin:0">' + esc(question) + '</p>', [
      { texte: 'Non', sec: true }, { texte: 'Oui', defaut: true, action: oui }
    ]);
  }

  async function appeler(destination, type, source, digits) {
    const p = new URLSearchParams({ action: digits ? 'callanddigits' : 'call', destination, type });
    if (source) p.set('source', source);
    if (digits) p.set('digits', digits);
    if (digits) toast('Veuillez décrocher, l\'extension sera composée une fois l\'appel initialisé', 4000);
    try {
      const r = await texte('controlleurs/controlleur_asterisk.php?' + p + '&_=' + Date.now());
      if (r.trim()) toast(r.replace(/<[^>]*>/g, ''));
    } catch (e) { toast('Échec de la communication avec le serveur'); }
  }

  function choisir(titre, items, ok, bouton) {
    const zone = document.createElement('div');
    zone.innerHTML = '<input type="search" placeholder="Rechercher (nom, extension, numéro)…" autocomplete="off"><div class="choix"></div>';
    const champ = $('input', zone), liste = $('.choix', zone);
    let visibles = [], idx = 0;
    const rendre = () => {
      const f = champ.value.toLowerCase().trim();
      visibles = (f ? items.filter(i => (i[0] + ' ' + i[1]).toLowerCase().includes(f)) : items).slice(0, 200);
      idx = Math.min(idx, Math.max(visibles.length - 1, 0));
      liste.innerHTML = visibles.map((i, n) => '<div data-n="' + n + '" class="' + (n === idx ? 'sel' : '') + '">' + esc(i[0]) + ' (' + esc(formatTel(i[1])) + ')</div>').join('') || '<div>Aucun résultat</div>';
    };
    const valider = () => { if (!visibles[idx]) return false; return ok(visibles[idx][1]); };
    champ.addEventListener('input', () => { idx = 0; rendre(); });
    champ.addEventListener('keydown', e => {
      if (e.key === 'ArrowDown') { idx = Math.min(idx + 1, visibles.length - 1); rendre(); e.preventDefault(); }
      if (e.key === 'ArrowUp') { idx = Math.max(idx - 1, 0); rendre(); e.preventDefault(); }
    });
    liste.addEventListener('click', e => { const n = e.target.closest('[data-n]'); if (n) { idx = +n.dataset.n; rendre(); } });
    liste.addEventListener('dblclick', () => $('button[data-defaut="1"]', liste.closest('dialog')).click());
    rendre();
    dialogue(titre, zone, [{ texte: 'Annuler', sec: true }, { texte: bouton, defaut: true, action: valider }], { focus: 'input' });
  }

  function formatTel(n) {
    const s = String(n).replace(/\D/g, '');
    if (s.length === 10) return s.replace(/(\d{3})(\d{3})(\d{4})/, '$1-$2-$3');
    if (s.length === 11) return s.replace(/(\d)(\d{3})(\d{3})(\d{4})/, '$1-$2-$3-$4');
    if (s.length === 7) return s.replace(/(\d{3})(\d{4})/, '$1-$2');
    return n;
  }

  function saisieNumero(titre, valeur, ok) {
    const zone = document.createElement('div');
    zone.innerHTML = '<input type="text" maxlength="11" inputmode="numeric" autocomplete="off">';
    const champ = $('input', zone);
    champ.value = valeur || '';
    champ.addEventListener('input', () => { champ.value = champ.value.replace(/\D/g, ''); });
    dialogue(titre, zone, [{ texte: 'Annuler', sec: true }, { texte: 'Composer', defaut: true, action: () => { if (!champ.value) return false; ok(champ.value); } }], { focus: 'input' });
  }

  async function colleNumero(ok) {
    let t = '';
    try { t = await navigator.clipboard.readText(); } catch (e) { }
    saisieNumero('Coller un numéro', validerDestination(String(t).replace(/\D/g, '').substr(0, 11)), ok);
  }

  function bottinOctopus(type) {
    const zone = document.createElement('div');
    zone.innerHTML = '<p style="margin:0 0 8px">Recherche (nom, prénom ou # d\'employé). 3 caractères minimum.</p><input type="search" autocomplete="off">' +
      '<div style="max-height:55vh;overflow:auto;margin-top:8px"><table><thead><tr><th class="g">Nom</th><th>Téléphone</th><th>Extension</th><th>Mobile</th><th>Site</th><th>Maison</th><th>Département</th></tr></thead><tbody></tbody></table></div>';
    const champ = $('input', zone), corps = $('tbody', zone);
    let minuterie = null, ctrl = null;
    const lien = (num, label, ext) => num ? '<span class="lien" data-n="' + esc(num.replace(/\D/g, '')) + '"' + (ext ? ' data-x="' + esc(ext) + '"' : '') + '>' + esc(label == null ? num : label) + '</span>' : '';
    champ.addEventListener('input', () => {
      clearTimeout(minuterie);
      if (ctrl) ctrl.abort();
      if (champ.value.replace(/[*\s]/g, '').length < 3) { corps.innerHTML = ''; return; }
      minuterie = setTimeout(async () => {
        ctrl = new AbortController();
        try {
          const r = await fetch('queues.php?action=getcontentjson&item=searchoctopus&searchoctopusfilter=' + encodeURIComponent(champ.value), { signal: ctrl.signal, cache: 'no-store' });
          const l = Object.values(JSON.parse(await r.text()));
          corps.innerHTML = l.map(u => '<tr><td class="g">' + esc(u.FirstName + ' ' + u.LastName) + '</td><td>' + lien(u.Phone) + '</td><td>' + (u.PhoneExtension ? lien(u.Phone, u.PhoneExtension, u.PhoneExtension) : '') + '</td><td>' + lien(u.MobilePhone) + '</td><td>' + esc(u.Site) + '</td><td>' + esc(u.HomePhone) + '</td><td>' + esc(u.Departement) + '</td></tr>').join('') || '<tr><td colspan="7">Aucun résultat</td></tr>';
        } catch (e) { if (e.name !== 'AbortError') corps.innerHTML = '<tr><td colspan="7" class="erreur">Erreur de recherche</td></tr>'; }
      }, 350);
    });
    corps.addEventListener('click', e => {
      const s = e.target.closest('[data-n]');
      if (!s || !s.dataset.n) return;
      s.dataset.x ? appeler(validerDestination(s.dataset.n), 'callanddigit', '', s.dataset.x) : appeler(validerDestination(s.dataset.n), type);
    });
    dialogue('Bottin Octopus', zone, [{ texte: 'Fermer', defaut: true }], { focus: 'input', sansEntree: true });
  }

  function popup(p) {
    switch (p.t) {
      case 1: return confirmer('Voulez-vous vraiment appeler ' + p.nom + '?', () => appeler(p.dest, p.type, p.src));
      case 2: return confirmer('Voulez-vous vraiment appeler la file ' + p.nom + '?', () => appeler(p.dest, p.type, p.src));
      case 3: return confirmer('Voulez-vous vraiment prendre l\'appel de la file ' + p.nom + '?', () => appeler(p.dest, p.type, p.src));
    }
  }

  function transferer() {
    const a = etat.appel;
    if (!a || !a.callerid) return;
    choisir('Transférer l\'appel — choisir la destination', BOOT.bottin, num => { appeler(num, 'redirige', a.channel); }, 'Transférer');
  }

  async function changerStatut(id, raison) {
    const a = etat.agent;
    if ((a.en_pause && String(a.en_pause_type) === String(id) && (a.en_pause_raison_2 || '') === raison) || (!a.en_pause && +id === -1)) return toast('Statut déjà activé', 1000);
    try {
      await ids('/voip/changeagentstatus.php', { method: 'POST', headers: { 'Content-Type': 'application/x-www-form-urlencoded' }, body: 'status=absence&absence%5Bid%5D=' + id + '&async=false' });
      await texte('controlleurs/controlleur_input.php', { method: 'POST', headers: { 'Content-Type': 'application/x-www-form-urlencoded' }, body: new URLSearchParams({ action: 'setPauseTdb', pause: 1, type: id, raison }).toString() });
      etat.agent.en_pause_type = id;
      toast('Statut changé', 1000);
    } catch (e) { toast('Impossible de joindre le serveur IDS (' + IDS + '). Vérifie ta session IDS.', 4000); }
  }

  async function connexionIds(action) {
    try {
      if (action === -2) { await ids('/voip/changeagentstatus.php?status=opensession&interface=' + encodeURIComponent(etat.agent.extension || '')); toast('Connection effectuée', 1000); }
      if (action === -3) { await ids('/voip/changeagentstatus.php?status=endsession'); toast('Déconnection effectuée', 1000); }
    } catch (e) { toast('Impossible de joindre le serveur IDS (' + IDS + ').', 4000); }
  }

  function raisonPopup(id) {
    id = parseInt(id, 10);
    if (id === -2 || id === -3) return connexionIds(id);
    if ([5, 6, 7].includes(id)) {
      const zone = document.createElement('div');
      zone.innerHTML = '<p style="margin:0 0 8px">' + (id === 7 ? 'Décrire brièvement le mandat actuel' : 'Inscrire le numéro de requête Octopus si possible.') + '</p><input type="text" maxlength="25" autocomplete="off">';
      const champ = $('input', zone);
      if (id !== 7) champ.addEventListener('input', () => { champ.value = champ.value.replace(/[^0-9-]/g, ''); });
      return dialogue('Confirmation', zone, [{ texte: 'Passer', sec: true, action: () => { changerStatut(id, ''); } }, { texte: 'Ok', defaut: true, action: () => { changerStatut(id, champ.value); } }], { focus: 'input' });
    }
    changerStatut(id, '');
  }

  function lienMenu(menu) {
    const b = $('button', menu);
    b.addEventListener('click', e => { e.stopPropagation(); $$('.menu.ouvert').forEach(m => m !== menu && m.classList.remove('ouvert')); menu.classList.toggle('ouvert'); });
  }

  function construire() {
    const u = BOOT.user;
    const th = store.get('theme') || 'auto';
    document.body.insertAdjacentHTML('afterbegin',
      '<header class="barre"><div class="gauche">' +
      '<span class="titre">' + esc(TITRE) + '</span>' +
      CONTACTS.map(c => '<span class="num">' + esc(c[0]) + ' : <b>' + esc(c[1]) + '</b></span>').join('') +
      '</div><div class="droite"><span class="synchro" id="synchro"></span><span class="vues">' + [['', 'Tout'], ['files', 'Files'], ['agents', 'Agents']].map(v => '<a href="' + (v[0] ? '?vue=' + v[0] : location.pathname) + '" class="' + (VUE === v[0] ? 'actif' : '') + '">' + v[1] + '</a>').join('') + '</span><span class="zoom"><button id="z-ajuster" title="Ajuster automatiquement à la taille de l&#39;écran"></button><button id="z-moins" title="Réduire">A−</button><button id="z-plus" title="Agrandir">A+</button></span>' +
      ((LIENS.length || (u && u.gda)) ? '<div class="menu" id="m-liens"><button>Liens</button><div class="liste">' +
      LIENS.map(l => '<a href="' + esc(l[1]) + '" target="_blank" rel="noopener">' + esc(l[0]) + '</a>').join('') +
      (u && u.gda ? '<a href="/gda" target="_blank">GDA</a>' : '') + '</div></div>' : '') +
      (BOOT.docs ? '<div class="menu" id="m-docs"><button>Documents</button><div class="liste docs"></div></div>' : '') +
      '<div class="menu" id="m-theme"><button>Thème</button><div class="liste">' +
      ['auto|Système', 'light|Clair', 'dark|Sombre'].map(x => { const [k, n] = x.split('|'); return '<div class="item' + (th === k ? ' actif' : '') + '" data-th="' + k + '">' + n + '</div>'; }).join('') +
      '<hr><div class="item" id="aide">Aide</div></div></div>' +
      (u ? '<div class="menu" id="m-user"><button>' + esc(u.nom) + ' (' + esc(u.extension) + ')</button><div class="liste" id="liste-user"></div></div><span class="etat" id="etat">…</span>' : '') +
      '</div></header>' +
      '<main>' +
      '<section class="carte s-files"><h2>Files d\'attente</h2><div id="queues" class="attente">Chargement…</div></section>' +
      (u ? '<section class="carte s-actions"><h2>Appels</h2><div class="actions">' +
        '<button class="btn" id="b-bottin">Bottin…</button><button class="btn" id="b-octopus">Bottin Octopus…</button><button class="btn" id="b-combine">Combiné…</button><button class="btn" id="b-coller">Coller…</button>' +
        '<div class="transfert" id="transfert"><span id="t-id"></span><button class="btn" id="b-transfert">Transfert direct…</button></div></div></section>' : '') +
      '<section class="carte s-agents"><h2>Agents</h2><div id="agents" class="attente">Chargement…</div></section>' +
      '<section class="carte s-octo"><h2>Octopus</h2><table class="octopus"><thead><tr><th></th><th title="Demandes ouvertes sans responsable assigné (toutes dates)">Non assignés</th><th title="Demandes créées aujourd\'hui et toujours ouvertes">Créés aujourd\'hui (ouverts)</th><th title="Demandes créées hier et toujours ouvertes">Créés hier (ouverts)</th></tr></thead><tbody>' +
      ['Incident|in', 'SR|sr', 'Tâche|tache'].map(x => { const [n, k] = x.split('|'); return '<tr><th class="g">' + n + '</th>' + ['nouveau', 'today', 'yesterday'].map(p => '<td id="octopus' + k + p + '">—</td>').join('') + '</tr>'; }).join('') +
      '</tbody></table></section>' +
      '<section class="carte s-legende"><h2>Légende</h2><div class="legende">' +
      '<div class="t">Agents</div><div><i class="pastille p-disponible"></i>Disponible</div><div><i class="pastille p-enpause"></i>Non disponible</div><div><i class="pastille p-debranche"></i>Téléphone déconnecté</div><div></div>' +
      '<div class="t">Agents disponibles</div><div><i class="pastille p-enappel"></i>Appel provenant d\'une file</div><div><i class="pastille p-finalise"></i>Finalise un appel</div><div><i class="pastille p-enappeldirect"></i>Appel direct</div><div><i class="pastille p-sonne"></i>Téléphone sonne</div>' +
      '<div class="t">Files</div><div><i class="pastille p-disponible"></i>Agent(s) disponible(s)</div><div><i class="pastille p-enpause"></i>Aucun agent disponible</div><div><i class="pastille p-enappel"></i>Appel(s) en attente</div><div></div>' +
      '</div></section></main>' +
      '<footer class="pied-page"><img class="logo logo-clair" src="' + esc(LOGO_CLAIR) + '" alt="" onerror="this.remove()"><img class="logo logo-sombre" alt=""><div class="pied">' + esc(TITRE) + ' v' + VERSION + (BOOT.pied ? ' - ' + esc(BOOT.pied) : '') + '</div></footer>');
    logoSombre();

    const docs = $('#m-docs .docs') || document.createElement('div');
    docs.innerHTML = BOOT.docs || '';
    $$('ul.dossier', docs).forEach(ul => {
      const desc = ul.classList.contains('desc');
      Array.from(ul.children).sort((a, b) => (a.textContent > b.textContent ? 1 : a.textContent < b.textContent ? -1 : 0) * (desc ? -1 : 1)).forEach(li => ul.appendChild(li));
    });
    const premier = docs.firstElementChild;
    if (premier && premier.tagName === 'A' && premier.textContent === 'Documents') premier.remove();

    $$('header > .menu').forEach(lienMenu);
    document.addEventListener('click', () => $$('.menu.ouvert').forEach(m => m.classList.remove('ouvert')));
    $$('[data-th]').forEach(el => el.addEventListener('click', () => { store.set('theme', el.dataset.th); appliquerTheme(); $$('[data-th]').forEach(x => x.classList.toggle('actif', x === el)); }));
    $('#aide').addEventListener('click', aide);

    if (u) {
      $('#liste-user').innerHTML = '<div class="item disconnected" data-r="-2">Connecter</div><div class="item connected" data-r="-3">Déconnecter</div><hr class="connected">' +
        RAISONS.map(r => '<div class="item connected raison" data-r="' + r[0] + '">' + r[1] + '</div>').join('');
      $$('#liste-user [data-r]').forEach(el => el.addEventListener('click', () => raisonPopup(el.dataset.r)));
      $('#b-bottin').onclick = () => choisir('Bottin — choisir la destination', BOOT.bottin, num => { appeler(validerDestination(num), 'composer'); }, 'Composer');
      $('#b-octopus').onclick = () => bottinOctopus('composer');
      $('#b-combine').onclick = () => saisieNumero('Inscrire la destination', '', n => appeler(validerDestination(n), 'composer'));
      $('#b-coller').onclick = () => colleNumero(n => appeler(validerDestination(n), 'composer'));
      $('#b-transfert').onclick = transferer;
    }
    $('#z-ajuster').onclick = () => { store.set('ajuster', store.get('ajuster') === '0' ? '1' : '0'); zoom(0); };
    $('#z-moins').onclick = () => zoom(-0.1);
    $('#z-plus').onclick = () => zoom(0.1);
    zoom(0);
    appliquerTheme();
    if (u) afficherStatut();
  }

  function ajuster() {
    const r = document.documentElement, auto = store.get('ajuster') !== '0';
    const b = $('#z-ajuster');
    if (b) { b.textContent = auto ? 'Ajusté' : 'Manuel'; $('#z-moins').disabled = $('#z-plus').disabled = auto; }
    r.style.setProperty('--auto', 1);
    if (!auto) return;
    let a = 1;
    for (let i = 0; i < 6; i++) {
      const h = document.body.getBoundingClientRect().height, H = window.innerHeight;
      if (h <= H && h >= H * 0.97) break;
      a = Math.min(1.8, Math.max(0.4, a * (H / h) * (h > H ? 0.99 : 0.995)));
      r.style.setProperty('--auto', a);
    }
  }
  let ajusterAttente = 0;
  const ajusterPlus = () => { cancelAnimationFrame(ajusterAttente); ajusterAttente = requestAnimationFrame(ajuster); };
  window.addEventListener('resize', ajusterPlus);

  function zoom(delta) {
    const v = Math.min(2, Math.max(0.6, (parseFloat(store.get('echelle')) || 1) + delta));
    store.set('echelle', v.toFixed(2));
    document.documentElement.style.setProperty('--echelle', v);
    ajusterPlus();
  }

  function appliquerTheme() {
    const t = store.get('theme') || 'auto';
    if (t === 'auto') document.documentElement.removeAttribute('data-theme'); else document.documentElement.setAttribute('data-theme', t);
  }

  function aide() {
    dialogue('Aide — ' + TITRE + ' v' + VERSION,
      '<p style="margin-top:0"><b>Files</b> : vert = agent disponible, gris = aucun agent, rouge = appel(s) en attente (le chronomètre indique l\'attente la plus longue). Clique sur le nom d\'une file pour prendre son appel (si en attente depuis plus de 15 s) ou sur son extension pour l\'appeler.</p>' +
      '<p><b>Agents</b> : la couleur indique l\'état (voir la légende). Clique sur un nom pour l\'appeler. Le « /n » à côté du dernier appel est le temps de finalisation restant.</p>' +
      '<p><b>Octopus</b> : « Non assignés » = demandes ouvertes sans responsable. « Créés aujourd\'hui / hier (ouverts) » = demandes créées ce jour-là et toujours ouvertes (celles déjà résolues ne sont pas comptées). Groupes 1 et 2 seulement ; les tâches actives seulement.</p>' +
      '<p><b>Appels</b> : Bottin (liste filtrable, ↑ ↓ Entrée), Bottin Octopus (3 caractères minimum), Combiné (saisie d\'un numéro), Coller (numéro du presse-papiers). « Transfert direct » apparaît pendant un appel.</p>' +
      '<p><b>Statut</b> : menu à ton nom (Présent, Pause, Investigation…). Les changements passent par le serveur IDS (' + IDS + ') : ta session IDS doit être ouverte dans ce navigateur.</p>' +
      '<p style="margin-bottom:0"><b>Rafraîchissement</b> : files et agents toutes les 2 s, Octopus toutes les 10 s. La mise à jour se met en pause quand l\'onglet est caché.</p>',
      [{ texte: 'Fermer', defaut: true }]);
  }

  const classeAgent = c => String(c || '').split(/\s+/).filter(x => /^(disponible|nondisponible|enappeldirect|enappel|finalise|sonne|enpause|debranche)$/.test(x)).join(' ');

  function rendreFiles() {
    const l = etat.queues;
    const conteneur = $('#queues');
    conteneur.className = '';
    conteneur.innerHTML = '<table class="queues"><thead><tr class="sup"><th colspan="6"></th><th colspan="4">Depuis le début de la journée</th></tr><tr><th class="g">File</th><th>Ext.</th><th>Opt.</th><th>Appels en attente</th><th>Temps d&#39;attente en cours</th><th>Agents disponibles</th><th>Appels répondus</th><th>Appels abandonnés (&gt; 15 sec.)</th><th>Temps d&#39;attente moy. (m)</th><th>Durée d&#39;appel moy. (m)</th></tr></thead><tbody>' +
      l.map(q => {
        const nom = parseLien(q.nom), ext = parseLien(q.extension);
        const cls = ['avecagent', 'aucunagent', 'appelencours'].includes(q.css_class) ? q.css_class : '';
        return (q.blankbefore ? '<tr class="espace"><td colspan="10"></td></tr>' : '') +
          '<tr class="' + cls + '" data-q="' + esc(q.nom_asterisk) + '"><th class="g">' + (nom.popup ? '<span class="lien" data-p="' + esc(JSON.stringify(nom.popup)) + '">' + esc(nom.texte) + '</span>' : esc(nom.texte)) + '</th>' +
          '<td>' + (ext.popup ? '<span class="lien" data-p="' + esc(JSON.stringify(ext.popup)) + '">' + esc(ext.texte) + '</span>' : esc(ext.texte)) + '</td>' +
          '<td>' + esc(q.opt) + '</td><td>' + esc(q.appels_attente) + '</td>' +
          '<td class="attente-compteur" data-since="' + esc(q.attente_encours || '') + '">---</td>' +
          '<td title="' + esc(q.agents_connectes) + '">' + esc(q.nbr_agents_connectes) + '</td>' +
          '<td>' + esc(q.appels_repondus) + '</td><td>' + esc(q.appels_abandonnes) + '</td><td>' + esc(q.temps_dattente_moy) + '</td><td>' + esc(q.duree_dappel_moy) + '</td></tr>';
      }).join('') + '</tbody></table>';
  }

  function rendreAgents() {
    const l = etat.agents.filter(a => +a.connecte > 0);
    const conteneur = $('#agents');
    conteneur.className = '';
    if (!l.length) { conteneur.className = 'attente'; conteneur.textContent = 'Aucun agent connecté'; return; }
    let groupe = null;
    conteneur.innerHTML = '<table class="agents"><thead><tr><th class="g">Agent</th><th>En appel</th><th>Disponibilité</th><th>Appels répondus</th><th>Dernier appel (m) / Finalise (s)</th></tr></thead><tbody>' +
      l.map(a => {
        let h = '';
        if (a.queuegroupe !== groupe) { groupe = a.queuegroupe; if (+groupe !== 0) h += '<tr class="groupe-titre"><td colspan="5">' + esc(a.queuegroupenom) + '</td></tr>'; }
        const nom = parseLien(a.prenom_nom);
        return h + '<tr class="' + esc(classeAgent(a.css_class)) + '" data-a="' + esc(a.extension) + '"' +
          ' data-cid="' + esc(a.appel_callerid || '') + '" data-ad="' + esc(a.appel || '') + '" data-pd="' + esc(a.pause || '') + '" data-pr="' + esc(a.pause_raison || '') + '" data-pr2="' + esc(a.pause_raison_2 || '') + '"' +
          ' data-dd="' + esc(a.dernier_appel || '') + '" data-da="' + esc(a.dernier_appel_attente || 0) + '">' +
          '<th class="g">' + (nom.popup ? '<span class="lien" data-p="' + esc(JSON.stringify(nom.popup)) + '">' + esc(nom.texte) + '</span>' : esc(nom.texte)) + '</th>' +
          '<td class="c-appel"></td><td class="c-pause"></td><td>' + esc(a.nbr_appels_journee) + '</td><td class="c-dernier"></td></tr>';
      }).join('') + '</tbody></table>';
  }

  function tic() {
    $$('#queues [data-since]').forEach(td => {
      const s = td.dataset.since ? secondesDepuis(td.dataset.since) : null;
      td.textContent = s == null ? '---' : duree(s);
    });
    $$('#agents tr[data-a]').forEach(tr => {
      const d = tr.dataset;
      const sa = d.ad && d.cid ? secondesDepuis(d.ad) : null;
      $('.c-appel', tr).textContent = sa == null ? '---' : d.cid + '(' + duree(sa) + ')';
      const sp = d.pd && d.pr ? secondesDepuis(d.pd) : null;
      const cp = $('.c-pause', tr);
      if (sp == null) cp.textContent = '---';
      else {
        cp.textContent = d.pr + '(' + duree(sp) + ')';
        if (d.pr2) {
          cp.appendChild(document.createElement('br'));
          cp.appendChild(document.createTextNode(d.pr2));
          const b = document.createElement('button');
          b.className = 'copier'; b.title = 'Copier'; b.textContent = '⧉'; b.dataset.copie = d.pr2;
          cp.appendChild(b);
        }
      }
      const sd = d.dd ? secondesDepuis(d.dd) : null;
      const cd = $('.c-dernier', tr);
      if (sd == null) cd.textContent = '---';
      else { const r = (+d.da || 0) - sd; cd.textContent = duree(sd) + (r > 0 ? '/' + r : ''); }
    });
    if (BOOT.user) afficherStatut();
  }

  function afficherStatut() {
    const a = etat.agent, el = $('#etat');
    if (!el) return;
    const conn = +a.connecte === 1;
    $$('#liste-user .connected').forEach(x => x.style.display = conn ? '' : 'none');
    $$('#liste-user .disconnected').forEach(x => x.style.display = conn ? 'none' : '');
    $$('#liste-user .raison').forEach(x => x.classList.toggle('actif', conn && ((!+a.en_pause && x.dataset.r === '0') || (+a.en_pause && String(a.en_pause_type) === x.dataset.r))));
    let cls = 'deconnecte', txt = 'Déconnecté', couleur = '#0a4d8c';
    if (conn) {
      if (!+a.en_pause) { cls = 'present'; txt = 'Présent'; couleur = '#15803d'; }
      else if (a.en_pause_depuis) { cls = 'enpause'; const s = secondesDepuis(a.en_pause_depuis); txt = (a.en_pause_raison || 'Pause') + (s == null ? '' : ' (' + duree(s) + ')'); couleur = '#64748b'; }
    }
    el.className = 'etat ' + cls;
    if (el.textContent !== txt) el.textContent = txt;
    favicon(couleur);
  }

  let faviconCouleur = '';
  function favicon(c) {
    if (c === faviconCouleur) return;
    faviconCouleur = c;
    let l = $('link[rel="icon"]');
    if (!l) { l = document.createElement('link'); l.rel = 'icon'; document.head.appendChild(l); }
    l.href = 'data:image/svg+xml,' + encodeURIComponent('<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 16 16"><circle cx="8" cy="8" r="7" fill="' + c + '"/></svg>');
  }

  function majTransfert() {
    const t = $('#transfert');
    if (!t) return;
    const a = etat.appel;
    t.classList.toggle('visible', !!(a && a.callerid));
    if (a && a.callerid) $('#t-id').textContent = a.callerid;
  }

  let enCours = { fast: false, status: false, divers: false };
  let minuteries = [];
  let derniereSynchro = Date.now();

  function verifierSynchro() {
    const el = $('#synchro');
    if (el && Date.now() - derniereSynchro > 10000) el.classList.add('perime');
  }
  async function boucle(nom, delai, fn) {
    if (enCours[nom]) return;
    enCours[nom] = true;
    try { await fn(); } catch (e) { } finally {
      enCours[nom] = false;
      minuteries.push(setTimeout(() => boucle(nom, delai, fn), delai));
    }
  }

  const lister = o => (o && typeof o === 'object') ? (Array.isArray(o) ? o : Object.values(o)) : [];

  async function majRapide() {
    const d = await json('fast');
    etat.queues = lister(d.queues);
    etat.agents = lister(d.agents);
    etat.appel = d.appelencours && typeof d.appelencours === 'object' ? d.appelencours : null;
    const sq = JSON.stringify(etat.queues);
    const sa = JSON.stringify(etat.agents);
    let change = false;
    if (sq !== etat.sig.q) { etat.sig.q = sq; rendreFiles(); change = true; }
    if (sa !== etat.sig.a) { etat.sig.a = sa; rendreAgents(); change = true; }
    if (change) ajusterPlus();
    derniereSynchro = Date.now();
    $('#synchro').textContent = 'Dernière synchro : ' + new Date().toTimeString().substr(0, 8);
    $('#synchro').classList.remove('perime');
    majTransfert();
    tic();
  }
  async function majStatut() {
    const d = await json('status');
    if (d && d.reboot != null && +d.reboot !== REBOOT) { location.reload(); return; }
    etat.agent = (d && d.agent && typeof d.agent === 'object') ? d.agent : {};
    afficherStatut();
  }
  async function majDivers() {
    const d = await json('divers');
    lister(d).forEach(x => { const el = document.getElementById(x.id); if (el) el.textContent = x.value; });
  }

  function demarrer() {
    minuteries.forEach(clearTimeout); minuteries = [];
    derniereSynchro = Date.now();
    boucle('fast', 2000, majRapide);
    if (BOOT.user) boucle('status', 2000, majStatut);
    boucle('divers', 10000, majDivers);
    minuteries.push(setInterval(tic, 1000));
    minuteries.push(setInterval(verifierSynchro, 1000));
  }

  document.addEventListener('visibilitychange', () => {
    if (document.hidden) { minuteries.forEach(t => { clearTimeout(t); clearInterval(t); }); minuteries = []; enCours = { fast: false, status: false, divers: false }; }
    else demarrer();
  });
  document.addEventListener('click', e => {
    const p = e.target.closest('[data-p]');
    if (p) { try { popup(JSON.parse(p.dataset.p)); } catch (x) { } }
    const c = e.target.closest('[data-copie]');
    if (c && navigator.clipboard) navigator.clipboard.writeText(c.dataset.copie).then(() => toast('Copié', 800));
  });

  construire();
  demarrer();
})();
