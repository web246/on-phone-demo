/* Supabase project settings. The anon key is designed for browser use; never put a service role key here. */
window.ONPHONE_SUPABASE = {
  url: 'https://xhtlczickzhsnktnwwhq.supabase.co',
  anonKey: 'eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6InhodGxjemlja3poc25rdG53d2hxIiwicm9sZSI6ImFub24iLCJpYXQiOjE3OTU3NDAyNzEsImV4cCI6MjExMTMxNjI3MX0.r4j4ppNwfTs1sMIvGxwOFc714QY1Lhge7uTNTpTGR_M'
};

window.ONPHONE_SUPABASE.isConfigured = Boolean(
  window.ONPHONE_SUPABASE.url &&
  !window.ONPHONE_SUPABASE.url.includes('YOUR_PROJECT') &&
  window.ONPHONE_SUPABASE.anonKey &&
  !window.ONPHONE_SUPABASE.anonKey.includes('*') &&
  !window.ONPHONE_SUPABASE.anonKey.includes('YOUR_') &&
  window.ONPHONE_SUPABASE.anonKey.length >= 20
);
