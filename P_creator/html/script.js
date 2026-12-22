//FIX CREATE Team DevKarimi

const app = document.getElementById('app');
const catList = document.getElementById('catList');
const controls = document.getElementById('controls');

let isSaving = false;

function setSavingState(saving) {
    isSaving = saving === true;
    const saveButton = document.getElementById('saveBtn');
    const saveLabel = saveButton && saveButton.querySelector('.save-label');
    if (saveButton) saveButton.disabled = isSaving;
    if (saveLabel) saveLabel.textContent = isSaving ? 'Saving…' : 'Save character';
    document.querySelectorAll('.gbtn, #randomizeBtn, #cancelBtn, .slider input[type="range"]').forEach((control) => {
        control.disabled = isSaving;
    });
}


const CATEGORY_ICONS = {
    basics: '<svg viewBox="0 0 24 24" aria-hidden="true"><circle cx="12" cy="7.5" r="3.5"/><path d="M4.5 20a7.5 7.5 0 0 1 15 0"/></svg>',
    face: '<svg viewBox="0 0 24 24" aria-hidden="true"><path d="M12 3.5c-4.1 0-6.8 3.1-6.8 8.1 0 5.4 3.1 8.9 6.8 8.9s6.8-3.5 6.8-8.9c0-5-2.7-8.1-6.8-8.1Z"/><path d="M9 10.5h.1m5.8 0h.1M9.5 15.5c1.5 1.3 3.5 1.3 5 0"/></svg>',
    skin: '<svg viewBox="0 0 24 24" aria-hidden="true"><path d="M12 3.5 13.8 9l5.7 1.8-5.7 1.8L12 18l-1.8-5.4-5.7-1.8L10.2 9 12 3.5Z"/><path d="m19 16 .7 2.1 2.1.7-2.1.7L19 22l-.7-2.5-2.3-.7 2.3-.7L19 16Z"/></svg>',
    hair: '<svg viewBox="0 0 24 24" aria-hidden="true"><path d="M5 19c0-8 2.4-13 7-15 4.6 2 7 7 7 15M5 11c3.3-.8 5.5-2.8 7-6M19 12c-3-.7-5.2-2.7-7-6"/><path d="M8 18v2m4-2v2m4-2v2"/></svg>',
    facial: '<svg viewBox="0 0 24 24" aria-hidden="true"><path d="M3.5 13c2-2.7 5.4-3.2 8.5-.7 3.1-2.5 6.5-2 8.5.7-1 3.4-3.6 5.3-6.4 4.1L12 16l-2.1 1.1C7.1 18.3 4.5 16.4 3.5 13Z"/><path d="M12 12v4"/></svg>',
    makeup: '<svg viewBox="0 0 24 24" aria-hidden="true"><path d="m4 20 9.8-9.8M12.5 4.5l7 7M14.2 2.8l7 7-2 2-7-7 2-2Z"/><path d="m3.5 20.5 3-1-2-2-1 3Z"/></svg>',
    body: '<svg viewBox="0 0 24 24" aria-hidden="true"><path d="m8 4-4 3 2.5 4 2.4-1.3V21h6.2V9.7l2.4 1.3L20 7l-4-3c-1.1 1-2.4 1.5-4 1.5S9.1 5 8 4Z"/></svg>',
    top: '<svg viewBox="0 0 24 24" aria-hidden="true"><path d="m8 4-5 3 2.5 5 2.8-1.5V21h7.4V10.5l2.8 1.5L21 7l-5-3c-1 1-2.3 1.5-4 1.5S9 5 8 4Z"/><path d="M9 5.5 12 9l3-3.5"/></svg>',
    bottom: '<svg viewBox="0 0 24 24" aria-hidden="true"><path d="M6 3h12l-1 18h-4l-1-9-1 9H7L6 3Z"/><path d="M6.5 7h11"/></svg>',
    accessory: '<svg viewBox="0 0 24 24" aria-hidden="true"><path d="M3 9h6l3 2 3-2h6v7h-6l-3-2-3 2H3V9Z"/><path d="M9 10.5h6m-6 3h6"/></svg>'
};

const CATEGORIES = [
    { key: 'base',      label: 'Basics',        ico: 'basics',   match: (n) => ['sex','mom','dad'].includes(n) },
    { key: 'face',      label: 'Face shape',    ico: 'face',     match: (n) => /^(face|nose|cheek|jaw|chin|eye|lips|brow|neck|chin)/.test(n) },
    { key: 'skin',      label: 'Skin details',  ico: 'skin',     match: (n) => /^(skin|complexion|blemish|sun|freckle|mole|age)/.test(n) },
    { key: 'hair',      label: 'Hair',          ico: 'hair',     match: (n) => /^hair/.test(n) },
    { key: 'facial',    label: 'Facial hair',   ico: 'facial',   match: (n) => /^(beard|eyebrow)/.test(n) },
    { key: 'makeup',    label: 'Makeup',        ico: 'makeup',   match: (n) => /^(makeup|blush|lipstick|eyes)/.test(n) && !/^(eyes)/.test(n) },
    { key: 'body',      label: 'Body',          ico: 'body',     match: (n) => /^(chest|bodyb|arms)/.test(n) },
    { key: 'top',       label: 'Upper outfit',  ico: 'top',      match: (n) => /^(tshirt|torso|decals)/.test(n) },
    { key: 'bottom',    label: 'Lower outfit',  ico: 'bottom',   match: (n) => /^(pants|shoes)/.test(n) },
    { key: 'accessory', label: 'Accessories',   ico: 'accessory',match: (n) => /^(mask|bproof|chain|helmet|glasses|ears|watch|bracelet|bag)/.test(n) },
];

let items = [];      
let currentCat = 'base';
let activeValues = {};

window.addEventListener('message', (event) => {
    const d = event.data || {};
    switch (d.action) {
        case 'open':
            setSavingState(false);
            app.classList.remove('hidden');
            if (d.firstTime) {
                const cancel = document.getElementById('cancelBtn');
                if (cancel) cancel.style.display = 'none';
            } else {
                const cancel = document.getElementById('cancelBtn');
                if (cancel) cancel.style.display = '';
            }
            break;
        case 'close':
            app.classList.add('hidden');
            break;
        case 'setup':
            items = d.items || [];
            activeValues = {};
            for (const it of items) activeValues[it.name] = it.value;
            buildCategories();
            selectCategory(currentCat);
            if (d.firstTime) {
                const cancel = document.getElementById('cancelBtn');
                if (cancel) cancel.style.display = 'none';
            }
            break;
        case 'saving':
            setSavingState(d.value === true);
            break;
        case 'randomized':
            for (const [name, val] of Object.entries(d.skin || {})) {
                activeValues[name] = val;
            }
            syncSliders();
            break;
        case 'gender':
            document.querySelectorAll('.gbtn').forEach(b => b.classList.toggle('active', b.dataset.gender === d.gender));
            break;
    }
});


function buildCategories() {
    catList.innerHTML = '';
    CATEGORIES.forEach((cat, idx) => {
        const li = document.createElement('li');
        li.dataset.cat = cat.key;
        if (idx === 0) li.classList.add('active');
        li.innerHTML = `<span class="ico">${CATEGORY_ICONS[cat.ico] || ''}</span><span>${cat.label}</span>`;
        li.addEventListener('click', () => selectCategory(cat.key));
        catList.appendChild(li);
    });
    currentCat = CATEGORIES[0].key;
}

function selectCategory(key) {
    currentCat = key;
    document.querySelectorAll('.cats li').forEach(li => li.classList.toggle('active', li.dataset.cat === key));
    renderControls();
}

function renderControls() {
    const cat = CATEGORIES.find(c => c.key === currentCat);
    const filtered = items.filter(it => cat.match(it.name));

    if (filtered.length === 0) {
        controls.innerHTML = `<div class="empty-cat">No options in this category.</div>`;
        return;
    }

    controls.innerHTML = '';
    for (const it of filtered) {
        controls.appendChild(buildSlider(it));
    }
}

function buildSlider(it) {
    const wrap = document.createElement('div');
    wrap.className = 'slider';

    const top = document.createElement('div');
    top.className = 'top';
    const label = document.createElement('label');
    label.textContent = it.label || it.name;
    const val = document.createElement('span');
    val.className = 'val';
    val.textContent = activeValues[it.name] ?? it.value;
    top.appendChild(label);
    top.appendChild(val);
    wrap.appendChild(top);

    const max = Math.max(1, Number(it.max) || 1);
    const input = document.createElement('input');
    input.type = 'range';
    input.min = 0;
    input.max = max;
    input.step = 1;
    input.name = it.name;
    input.value = activeValues[it.name] ?? it.value ?? 0;

    input.addEventListener('input', () => {
        const v = Number(input.value);
        activeValues[it.name] = v;
        val.textContent = v;
        fetch(`https://${GetParentResourceName()}/jade_change`, {
            method: 'POST',
            headers: { 'Content-Type': 'application/json' },
            body: JSON.stringify({ name: it.name, value: v })
        });
    });

    wrap.appendChild(input);
    return wrap;
}

function syncSliders() {
    document.querySelectorAll('.slider').forEach((wrap) => {
        const input = wrap.querySelector('input[type=range]');
        const val = wrap.querySelector('.val');
        if (input && input.dataset) {
            const name = input.name;
            if (name in activeValues) {
                input.value = activeValues[name];
                val.textContent = activeValues[name];
            }
        }
    });
}


const cameraHitbox = document.getElementById('cameraHitbox');
let cameraPointerId = null;
let cameraDragButton = null;
let previousPointer = null;
let queuedCameraDelta = { yaw: 0, pitch: 0 };
let cameraFramePending = false;

if (cameraHitbox) {
    cameraHitbox.addEventListener('contextmenu', (event) => event.preventDefault());
    cameraHitbox.addEventListener('wheel', (event) => {
        event.preventDefault();
        if (isSaving) return;
        nui('jade_camera_zoom', { delta: event.deltaY }).catch(() => {});
    }, { passive: false });

    cameraHitbox.addEventListener('pointerdown', (event) => {
        if (isSaving || (event.button !== 0 && event.button !== 2)) return;
        event.preventDefault();
        cameraPointerId = event.pointerId;
        cameraDragButton = event.button;
        previousPointer = { x: event.clientX, y: event.clientY };
        cameraHitbox.classList.add('dragging');
        cameraHitbox.setPointerCapture(event.pointerId);
    });

    cameraHitbox.addEventListener('pointermove', (event) => {
        if (event.pointerId !== cameraPointerId || !previousPointer || isSaving) return;
        const dx = event.clientX - previousPointer.x;
        const dy = event.clientY - previousPointer.y;
        previousPointer = { x: event.clientX, y: event.clientY };
        if (cameraDragButton === 0) queuedCameraDelta.yaw += dx;
        if (cameraDragButton === 2) queuedCameraDelta.pitch += dy;
        if (cameraFramePending) return;
        cameraFramePending = true;
        requestAnimationFrame(() => {
            cameraFramePending = false;
            const delta = queuedCameraDelta;
            queuedCameraDelta = { yaw: 0, pitch: 0 };
            if (delta.yaw || delta.pitch) nui('jade_camera_drag', delta).catch(() => {});
        });
    });

    const endCameraDrag = (event) => {
        if (event.pointerId !== cameraPointerId) return;
        cameraPointerId = null;
        cameraDragButton = null;
        previousPointer = null;
        cameraHitbox.classList.remove('dragging');
    };
    cameraHitbox.addEventListener('pointerup', endCameraDrag);
    cameraHitbox.addEventListener('pointercancel', endCameraDrag);
    cameraHitbox.addEventListener('lostpointercapture', endCameraDrag);
}


document.querySelectorAll('.gbtn').forEach(btn => {
    btn.addEventListener('click', () => {
        document.querySelectorAll('.gbtn').forEach(b => b.classList.toggle('active', b === btn));
        fetch(`https://${GetParentResourceName()}/jade_gender`, {
            method: 'POST',
            headers: { 'Content-Type': 'application/json' },
            body: JSON.stringify({ gender: btn.dataset.gender })
        });
    });
});

document.getElementById('randomizeBtn').addEventListener('click', () => {
    fetch(`https://${GetParentResourceName()}/jade_randomize`, {
        method: 'POST', headers: { 'Content-Type': 'application/json' }, body: '{}'
    });
});

document.getElementById('saveBtn').addEventListener('click', () => {
    fetch(`https://${GetParentResourceName()}/jade_save`, {
        method: 'POST', headers: { 'Content-Type': 'application/json' }, body: '{}'
    });
});

document.getElementById('cancelBtn').addEventListener('click', () => {
    fetch(`https://${GetParentResourceName()}/jade_cancel`, {
        method: 'POST', headers: { 'Content-Type': 'application/json' }, body: '{}'
    });
});

function nui(name, payload) {
    return fetch(`https://${GetParentResourceName()}/${name}`, {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify(payload || {})
    });
}

document.addEventListener('dragstart', (event) => event.preventDefault());
document.addEventListener('contextmenu', (event) => event.preventDefault());
