(() => {
  const $ = id => document.getElementById(id);
  const APP_BASE = new URL('.', document.currentScript.src);
  const routeUrl = slug => new URL(location.protocol === 'file:' ? `${slug}/index.html` : `${slug}/`, APP_BASE);
  const config = window.ONPHONE_SUPABASE || {};
  const authSection = document.querySelector('.individual-account-panel');
  const memberEntry = $('member-entry');
  const dashboard = $('customer-dashboard');
  const signupForm = $('individual-signup');
  const loginForm = $('individual-login');
  const db = config.isConfigured && window.supabase
    ? window.supabase.createClient(config.url, config.anonKey)
    : null;

  const escapeHtml = value => String(value ?? '').replace(/[&<>"']/g, char => ({
    '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;'
  })[char]);

  function setMode(mode) {
    const signup = mode === 'signup';
    signupForm.classList.toggle('hidden', !signup);
    loginForm.classList.toggle('hidden', signup);
    $('signup-tab').classList.toggle('active', signup);
    $('login-tab').classList.toggle('active', !signup);
    $('signup-tab').setAttribute('aria-selected', String(signup));
    $('login-tab').setAttribute('aria-selected', String(!signup));
  }

  function setMessage(id, text, isError = false) {
    const node = $(id);
    node.textContent = text;
    node.classList.toggle('error', isError);
  }

  async function loadDeliveries(userId) {
    const status = $('dashboard-message');
    status.classList.remove('error');
    status.textContent = 'Loading your delivery history…';
    const { data, error } = await db
      .from('deliveries')
      .select('reference,tracking_token,pickup,dropoff,service,status,created_at')
      .eq('customer_user_id', userId)
      .order('created_at', { ascending: false })
      .limit(50);
    if (error) {
      status.textContent = 'Your account is signed in, but delivery history is not available yet. Contact dispatch if you need help.';
      status.classList.add('error');
      return;
    }

    const rows = data || [];
    $('customer-deliveries').innerHTML = rows.map(delivery => {
      const trackUrl = routeUrl('track');
      trackUrl.searchParams.set('ref', delivery.reference);
      trackUrl.searchParams.set('token', delivery.tracking_token);
      return `<tr><td><strong>${escapeHtml(delivery.reference)}</strong></td><td>${escapeHtml(delivery.pickup)} → ${escapeHtml(delivery.dropoff)}</td><td>${escapeHtml(delivery.service)}</td><td class="status">${escapeHtml(delivery.status.replaceAll('_', ' '))}</td><td>${new Date(delivery.created_at).toLocaleDateString()}</td><td><a href="${trackUrl.href}">Track & message</a></td></tr>`;
    }).join('') || '<tr><td class="empty" colspan="6">No delivery requests are linked yet. Book while signed in and your saved requests will appear here.</td></tr>';
    status.textContent = rows.length ? `${rows.length} recent delivery request${rows.length === 1 ? '' : 's'}.` : '';
  }

  async function showSession(session) {
    if (!session?.user) {
      memberEntry.classList.remove('hidden');
      authSection.classList.remove('hidden');
      dashboard.classList.add('hidden');
      return;
    }
    const accountType = session.user.user_metadata?.account_type;
    if (accountType === 'onphone_business') {
      memberEntry.classList.add('hidden');
      dashboard.classList.add('hidden');
      return;
    }
    if (accountType !== 'onphone_individual') {
      memberEntry.classList.remove('hidden');
      authSection.classList.remove('hidden');
      dashboard.classList.add('hidden');
      setMode('login');
      setMessage('login-message', 'This login is not an individual customer account. Use the matching account section or staff sign-in.', true);
      return;
    }

    memberEntry.classList.add('hidden');
    authSection.classList.add('hidden');
    dashboard.classList.remove('hidden');
    $('customer-welcome').textContent = `Hello, ${session.user.user_metadata.full_name || 'there'}`;
    $('customer-contact').textContent = `${session.user.email || ''} · ${session.user.user_metadata.phone || ''}`;
    await loadDeliveries(session.user.id);
  }

  $('signup-tab').addEventListener('click', () => setMode('signup'));
  $('login-tab').addEventListener('click', () => setMode('login'));

  signupForm.addEventListener('submit', async event => {
    event.preventDefault();
    if (!db) {
      setMessage('signup-message', 'Account setup is not available yet. Please contact dispatch or book as a guest.', true);
      return;
    }
    const form = event.currentTarget;
    const button = form.querySelector('button[type="submit"]');
    const values = new FormData(form);
    button.disabled = true;
    setMessage('signup-message', 'Creating your account…');
    try {
      const { data, error } = await db.auth.signUp({
        email: values.get('email'),
        password: values.get('password'),
        options: {
          data: {
            account_type: 'onphone_individual',
            full_name: values.get('full_name'),
            phone: values.get('phone')
          },
          emailRedirectTo: routeUrl('account').href
        }
      });
      if (error) throw error;
      if (data.session) {
        setMessage('signup-message', 'Account created. Loading your customer account…');
        await showSession(data.session);
      } else {
        $('login-email').value = values.get('email');
        setMode('login');
        setMessage('login-message', 'No sign-in session was returned. If this is a new account, check your inbox and spam folder, confirm your email, then sign in. Existing customers can sign in here. An administrator can turn off Confirm email in Supabase to allow immediate sign-in for future signups.');
      }
    } catch (error) {
      setMessage('signup-message', error.message || 'We could not create your account. Check your details and try again.', true);
    } finally {
      button.disabled = false;
    }
  });

  loginForm.addEventListener('submit', async event => {
    event.preventDefault();
    if (!db) {
      setMessage('login-message', 'Account setup is not available yet. Please contact dispatch or book as a guest.', true);
      return;
    }
    const form = event.currentTarget;
    const button = form.querySelector('button[type="submit"]');
    const values = new FormData(form);
    button.disabled = true;
    setMessage('login-message', 'Signing in…');
    try {
      const { data, error } = await db.auth.signInWithPassword({
        email: values.get('email'),
        password: values.get('password')
      });
      if (error) throw error;
      await showSession(data.session);
    } catch (error) {
      setMessage('login-message', error.message || 'We could not sign you in. Check your details and try again.', true);
    } finally {
      button.disabled = false;
    }
  });

  $('customer-signout').addEventListener('click', async () => {
    if (!db) return;
    const { error } = await db.auth.signOut();
    if (error) {
      $('dashboard-message').textContent = `Could not sign out: ${error.message}`;
      $('dashboard-message').classList.add('error');
      return;
    }
    $('customer-deliveries').replaceChildren();
    setMessage('signup-message', '');
    setMessage('login-message', '');
  });

  if (!db) {
    $('account-setup-note').classList.remove('hidden');
    setMessage('signup-message', 'Account setup is not available yet. You can still book a delivery as a guest.', true);
    setMessage('login-message', 'Account setup is not available yet. You can still book a delivery as a guest.', true);
  } else {
    db.auth.onAuthStateChange((_event, session) => {
      window.setTimeout(() => showSession(session), 0);
    });
    db.auth.getSession().then(({ data, error }) => {
      if (error) {
        setMessage('login-message', `Could not check your sign-in: ${error.message}`, true);
        return;
      }
      return showSession(data.session);
    }).catch(error => {
      setMessage('login-message', error.message || 'Could not check your sign-in. Please refresh and try again.', true);
    });
  }
})();
