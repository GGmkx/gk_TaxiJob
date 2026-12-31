const meter = document.getElementById('meter');
const call = document.getElementById('call');

window.addEventListener('message', ({ data }) => {
  if (data?.call !== undefined) {   // prompt above the customer, x and y are 0..1 of the screen
    call.hidden = !data.call;
    if (!data.call) return;
    call.textContent = data.call.text;
    call.style.left = `${data.call.x * 100}%`;
    call.style.top = `${data.call.y * 100}%`;
    return;
  }
  if (typeof data?.show !== 'boolean') return;
  meter.hidden = !data.show;
  if (!data.show) return;
  meter.className = data.position;
  for (const id of ['title', 'label', 'km', 'fare']) {
    document.getElementById(id).textContent = data[id];
  }
});
