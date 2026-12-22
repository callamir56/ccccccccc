const box = document.getElementById('registerBox');
const yearSelect = document.getElementById('birthYear');
const monthSelect = document.getElementById('birthMonth');
const daySelect = document.getElementById('birthDay');
const form = document.getElementById('identityForm');

// FiveM CEF serves resource assets from its cfx-nui origin; use that explicit
// origin instead of relying on relative URL resolution inside the game.
const nuiResource = typeof GetParentResourceName === 'function' ? GetParentResourceName() : null;
if (nuiResource) {
    document.getElementById('brandLogo').src = `https://cfx-nui-${nuiResource}/html/img/persian-vice-logo.png?v=3`;
    document.getElementById('characterArt').src = `https://cfx-nui-${nuiResource}/html/img/registration-characters.png?v=3`;
}

// Handy browser preview without changing FiveM's normal NUI visibility behavior.
if (new URLSearchParams(window.location.search).has('preview')) {
    document.body.classList.add('preview-mode');
}

const currentYear = new Date().getFullYear();
for (let year = currentYear; year >= 1940; year--) {
    yearSelect.add(new Option(year, year));
}
for (let month = 1; month <= 12; month++) {
    monthSelect.add(new Option(String(month).padStart(2, '0'), String(month).padStart(2, '0')));
}
for (let day = 1; day <= 31; day++) {
    daySelect.add(new Option(String(day).padStart(2, '0'), String(day).padStart(2, '0')));
}

// Show / hide via NUI message
function setUI(show) {
    box.classList.toggle('visible', show);
    document.body.classList.toggle('has-ui', show);
}

window.addEventListener('message', (event) => {
    const action = event.data && event.data.action;
    if (action === 'showRegister') setUI(true);
    if (action === 'hideRegister') setUI(false);
});

function syncDays() {
    if (!yearSelect.value || !monthSelect.value) return;
    const year = Number(yearSelect.value);
    const month = Number(monthSelect.value);
    const daysInMonth = new Date(year, month, 0).getDate();

    const current = Number(daySelect.value);
    daySelect.innerHTML = '';
    daySelect.add(new Option('Day', '', true, true));
    for (let d = 1; d <= daysInMonth; d++) {
        const val = String(d).padStart(2, '0');
        daySelect.add(new Option(val, val));
    }
    if (current >= 1 && current <= daysInMonth) {
        daySelect.value = String(current).padStart(2, '0');
    }
}

yearSelect.addEventListener('change', syncDays);
monthSelect.addEventListener('change', syncDays);

form.addEventListener('submit', async (event) => {
    event.preventDefault();

    if (!yearSelect.value || !monthSelect.value || !daySelect.value) {
        setError('Please select your full date of birth.');
        return;
    }

    const button = form.querySelector('button');
    button.disabled = true;
    button.querySelector('span').textContent = 'Saving profile...';

    const payload = {
        firstname: document.getElementById('firstname').value.trim(),
        lastname: document.getElementById('lastname').value.trim(),
        dateofbirth: `${yearSelect.value}-${monthSelect.value}-${daySelect.value}`,
        height: document.getElementById('height').value,
        sex: document.getElementById('sex').value,
        phone: document.getElementById('phone').value.trim()
    };

    try {
        const resp = await fetch(`https://${GetParentResourceName()}/submitIdentity`, {
            method: 'POST',
            headers: { 'Content-Type': 'application/json' },
            body: JSON.stringify(payload)
        });

        if (resp && resp.ok) {
        }
    } catch (err) {
        setError('Failed to reach the server. Please try again.');
    } finally {
        button.disabled = false;
        button.querySelector('span').textContent = 'Confirm identity';
    }
});

function setError(message) {
    box.classList.add('shake');
    setTimeout(() => box.classList.remove('shake'), 500);
    fetch(`https://${GetParentResourceName()}/registrationError`, {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ message })
    });
}
