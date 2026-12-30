const stage = document.querySelector('.stage');
const controls = document.querySelector('.demo-tools');
const swap = controls.querySelector('[data-action="swap"]');
const status = document.querySelector('.demo [role="status"]');
const paneAt = slot => stage.querySelector(`[data-slot="${slot}"]`).dataset;
let next = 'b';

controls.hidden = false;
controls.addEventListener('click', event => {
  const button = event.target.closest('button');
  if (!button || button.disabled) return;

  const action = button.dataset.action;
  if (action === 'swap') {
    const a = paneAt('a');
    const b = paneAt(next);
    [a.slot, b.slot] = [b.slot, a.slot];
    next = stage.dataset.mode === 'dwindle' && next === 'b' ? 'c' : 'b';
    status.textContent = `${a.name} and ${b.name} swapped positions.`;
    return;
  }

  stage.dataset.mode = action;
  next = 'b';
  swap.disabled = action === 'floating';
  for (const option of controls.querySelectorAll('[aria-pressed]')) {
    option.setAttribute('aria-pressed', String(option === button));
  }
  const { name: left } = paneAt('a');
  const { name: right } = paneAt('b');
  const { name: third } = paneAt('c');
  status.textContent = {
    dwindle: `Dwindle: ${left} on the left, ${right} above ${third} on the right.`,
    floating: 'Three overlapping floating windows. Swap is unavailable.',
    scrolling: `Scrolling: ${left} and ${right} side by side, with a preview of ${third}.`,
  }[action];
});
