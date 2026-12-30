(() => {
  const $ = id => document.getElementById(id);
  const params = new URLSearchParams(location.search);
  const reference = params.get('ref');
  const token = params.get('token');
  const config = window.ONPHONE_SUPABASE || {};
  const steps = ['requested', 'quoted', 'confirmed', 'assigned', 'collected', 'in_transit', 'delivered'];
  const noticeKey = `onphone-arrival-${reference}`;
  let lastStatus = null;
  let pollBusy = false;
  let lastMapPoint = null;
  let lastMapRender = 0;

  const escapeHtml = value => String(value ?? '').replace(/[&<>"']/g, char => ({
    '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;'
  })[char]);
  const nice = value => String(value || '').replaceAll('_', ' ').replace(/\b\w/g, char => char.toUpperCase());

  if (!reference || !token) {
    $('track-title').textContent = 'Tracking link incomplete';
    $('track-route').textContent = 'Open the private link sent after the booking was saved.';
    $('customer-chat-form').classList.add('hidden');
    return;
  }
  if (!config.isConfigured || !window.supabase) {
    $('track-title').textContent = 'Tracking is not configured';
    $('track-route').textContent = 'Contact dispatch to check your delivery.';
    $('customer-chat-form').classList.add('hidden');
    return;
  }

  const db = window.supabase.createClient(config.url, config.anonKey);

  function renderMessages(messages) {
    const root = $('customer-messages');
    const atBottom = root.scrollHeight - root.scrollTop - root.clientHeight < 50;
    root.innerHTML = (messages || []).map(message => `
      <article class="customer-message ${message.sender_kind === 'customer' ? 'mine' : ''}">
        <header>${escapeHtml(message.sender_label || nice(message.sender_kind))}<time>${new Date(message.created_at).toLocaleString()}</time></header>
        <p>${escapeHtml(message.body)}</p>
        ${message.callback_phone ? `<a href="tel:${encodeURIComponent(message.callback_phone)}">Call ${escapeHtml(message.callback_phone)}</a>` : ''}
      </article>
    `).join('') || '<p class="chat-empty">No messages yet. Send dispatch a note if the rider needs more detail.</p>';
    if (atBottom) root.scrollTop = root.scrollHeight;
  }

  function renderTimeline(status) {
    const current = steps.indexOf(status);
    const exception = status === 'failed' || status === 'cancelled' ? status : null;
    $('track-timeline').innerHTML = steps.map((step, index) => `
      <li class="${current >= index ? 'done' : ''}"><span>${index + 1}</span>${nice(step)}</li>
    `).join('');
    if (exception) {
      $('track-timeline').insertAdjacentHTML('beforeend', `<li class="exception-step"><span>!</span>${nice(exception)}</li>`);
    }
  }

  function updateArrival(status) {
    if (status !== 'delivered') return;
    $('arrival-banner').classList.remove('hidden');
    if (!('Notification' in window) || Notification.permission !== 'granted') return;
    try {
      if (localStorage.getItem(noticeKey)) return;
      localStorage.setItem(noticeKey, '1');
      const notification = new Notification('Your On-Phone delivery has arrived', {
        body: `Delivery ${reference} was marked delivered.`
      });
      notification.onclick = () => window.focus();
    } catch (error) {
      $('track-updated').textContent = `Delivery arrived. Browser alert unavailable: ${error.message}`;
    }
  }

  function renderRiderMap(locationData) {
    const mapSection = $('live-rider-map');
    const status = $('rider-location-status');
    if (!['assigned', 'collected', 'in_transit'].includes(lastStatus)) {
      mapSection.classList.add('hidden');
      return;
    }
    mapSection.classList.remove('hidden');
    if (!locationData) {
      lastMapPoint = null;
      $('rider-map-frame').classList.add('hidden');
      status.textContent = 'No current live location. The rider may not have started sharing, or the last update expired.';
      return;
    }

    const latitude = Number(locationData.latitude);
    const longitude = Number(locationData.longitude);
    if (!Number.isFinite(latitude) || !Number.isFinite(longitude)) {
      status.textContent = 'The latest rider location was incomplete. Waiting for another update.';
      return;
    }

    const capturedAt = new Date(locationData.captured_at);
    const accuracy = locationData.accuracy_m === null ? NaN : Number(locationData.accuracy_m);
    status.textContent = `Updated ${capturedAt.toLocaleTimeString()}${Number.isFinite(accuracy) ? ` · Approx. accuracy ${Math.round(accuracy)} m` : ''}.`;
    $('rider-map-frame').classList.remove('hidden');

    const moved = !lastMapPoint || Math.abs(latitude - lastMapPoint.latitude) > 0.00015
      || Math.abs(longitude - lastMapPoint.longitude) > 0.00015;
    if (!lastMapPoint || moved || Date.now() - lastMapRender > 30000) {
      const embed = new URL('https://www.openstreetmap.org/export/embed.html');
      embed.searchParams.set('bbox', `${longitude - 0.006},${latitude - 0.004},${longitude + 0.006},${latitude + 0.004}`);
      embed.searchParams.set('layer', 'mapnik');
      embed.searchParams.set('marker', `${latitude},${longitude}`);
      $('rider-map-frame').src = embed.href;
      lastMapPoint = { latitude, longitude, captured_at: locationData.captured_at };
      lastMapRender = Date.now();
    } else {
      lastMapPoint.captured_at = locationData.captured_at;
    }
    $('rider-map-link').href = `https://www.openstreetmap.org/?mlat=${latitude}&mlon=${longitude}#map=16/${latitude}/${longitude}`;
  }

  async function refresh() {
    if (pollBusy) return;
    pollBusy = true;
    try {
      const { data, error } = await db.rpc('customer_delivery_portal', {
        p_reference: reference,
        p_token: token
      });
      if (error) throw error;
      if (!data) {
        $('track-title').textContent = 'Delivery not found';
        $('track-route').textContent = 'Check the reference and private tracking link, or contact dispatch.';
        $('customer-chat-form').classList.add('hidden');
        $('live-rider-map').classList.add('hidden');
        return;
      }

      $('track-title').textContent = data.reference;
      $('track-route').textContent = `${data.pickup} → ${data.dropoff} · ${data.service}`;
      $('track-status').textContent = nice(data.status);
      $('track-status').className = `track-status ${data.status}`;
      $('track-updated').textContent = `Last updated ${new Date(data.updated_at).toLocaleString()} · Refreshes automatically`;
      renderTimeline(data.status);
      renderMessages(data.messages);
      updateArrival(data.status);

      if (data.rider) {
        $('rider-name').textContent = data.rider.name;
        $('rider-vehicle').textContent = [data.rider.vehicle, data.rider.phone].filter(Boolean).join(' · ') || 'Assigned to your delivery';
        if (data.rider.phone) {
          $('rider-call').href = `tel:${encodeURIComponent(data.rider.phone)}`;
          $('rider-call').classList.remove('hidden');
        }
      } else {
        $('rider-name').textContent = 'Waiting for assignment';
        $('rider-vehicle').textContent = 'Dispatch will update this page when a rider is assigned.';
        $('rider-call').classList.add('hidden');
      }

      lastStatus = data.status;
      $('track-title').setAttribute('aria-label', `Delivery ${data.reference}, ${nice(data.status)}`);
      if (['assigned', 'collected', 'in_transit'].includes(data.status) && data.rider) {
        const { data: riderLocation, error: locationError } = await db.rpc('customer_delivery_location', {
          p_reference: reference,
          p_token: token
        });
        if (locationError) throw locationError;
        renderRiderMap(riderLocation);
      } else $('live-rider-map').classList.add('hidden');
    } catch (error) {
      $('track-route').textContent = `Tracking could not refresh: ${error.message || 'Check your connection and try again.'}`;
      if (lastStatus && ['assigned', 'collected', 'in_transit'].includes(lastStatus)) {
        $('live-rider-map').classList.remove('hidden');
        $('rider-location-status').textContent = `Live location update unavailable: ${error.message || 'check your connection'}.`;
      }
    } finally {
      pollBusy = false;
    }
  }

  $('notify-toggle').addEventListener('click', async () => {
    if (!('Notification' in window)) {
      $('chat-status').textContent = 'This browser does not support desktop notifications. Keep the tracking page open to see updates.';
      return;
    }
    const permission = await Notification.requestPermission();
    $('notify-toggle').textContent = permission === 'granted' ? 'Arrival alert enabled'
      : permission === 'denied' ? 'Notifications blocked in browser settings' : 'Enable arrival alert';
    if (permission === 'granted' && lastStatus === 'delivered') updateArrival('delivered');
  });

  $('customer-chat-form').addEventListener('submit', async event => {
    event.preventDefault();
    const form = event.currentTarget;
    const values = new FormData(form);
    const body = String(values.get('body') || '').trim();
    const phone = String(values.get('callback_phone') || '').trim();
    $('chat-status').textContent = 'Sending…';
    try {
      const { error } = await db.rpc('send_customer_delivery_message', {
        p_reference: reference,
        p_token: token,
        p_body: body,
        p_callback_phone: phone || null
      });
      if (error) throw error;
      form.reset();
      $('chat-status').textContent = 'Message sent to dispatch and your assigned rider.';
      await refresh();
    } catch (error) {
      $('chat-status').textContent = `Message could not be sent: ${error.message || 'check your connection and try again.'}`;
    }
  });

  refresh();
  window.setInterval(refresh, 6000);
})();
