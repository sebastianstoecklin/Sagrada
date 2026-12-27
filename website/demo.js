const stage = document.querySelector('.stage');
const controls = document.querySelector('.demo-tools');
const status = document.querySelector('[role="status"]');
const panes = Array.from(stage.children);
let next = 1;

controls.hidden = false;
controls.addEventListener('click', event => {
  const button = event.target.closest('button');
  if (!button) return;
  const action = button.dataset.action;
  if (action === 'swap') {
    const a = panes[0].dataset;
    const b = panes[next].dataset;
    [a.slot, b.slot] = [b.slot, a.slot];
    status.textContent = `${a.name} and ${b.name} swapped positions.`;
    next = next % (panes.length - 1) + 1;
    return;
  }
  stage.dataset.mode = action;
  for (const option of controls.querySelectorAll('[aria-pressed]')) {
    option.setAttribute('aria-pressed', String(option === button));
  }
  status.textContent = action === 'tile' ? 'Four windows in a tiled layout.' : 'Four overlapping floating windows.';
});
