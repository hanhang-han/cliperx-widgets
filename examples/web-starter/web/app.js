(function webStarter() {
  'use strict';
  const form = document.getElementById('note-form');
  const draft = document.getElementById('draft');
  const status = document.getElementById('status');
  const save = document.getElementById('save');
  const retry = document.getElementById('retry');
  let edited = false, loading = false, saving = false, disposed = false;
  let savedDraft = null, operation = 0, readFailed = false, saveFailed = false;

  function message(text, error = false) { status.textContent = text; status.dataset.error = String(error); }
  function controls() {
    save.disabled = loading || saving || disposed;
    save.textContent = saving ? '保存中…' : saveFailed ? '重试保存' : '保存';
    retry.hidden = !readFailed;
    retry.disabled = loading || saving || disposed;
  }
  function client() {
    const api = window.cliperx;
    if (!api || !api.state) throw new Error('请在支持此组件的灵剪中打开。');
    return api.state;
  }
  function validState(value) {
    if (!value || typeof value !== 'object' || Array.isArray(value)) throw new Error('已保存的内容无法读取，原数据未改动。');
    return value;
  }
  function errorText(error) { return String(error && error.message || '请稍后重试。').slice(0, 180); }
  function unsavedStatus() { message(draft.value === savedDraft ? '已保存' : '尚未保存'); }

  async function load() {
    if (loading || saving || disposed) return;
    const token = ++operation;
    loading = true; message('正在读取…'); controls();
    try {
      const value = validState(await client().get());
      if (disposed || token !== operation) return;
      savedDraft = typeof value.draft === 'string' ? value.draft : '';
      // A slow initial read or retry never replaces the user's newer input.
      if (!edited) draft.value = savedDraft;
      readFailed = false;
      if (!edited && !Object.hasOwn(value, 'draft')) message('写下后点击保存');
      else unsavedStatus();
    } catch (error) {
      if (disposed || token !== operation) return;
      readFailed = true; message('读取失败，输入已保留。' + errorText(error), true);
    } finally {
      if (!disposed && token === operation) { loading = false; controls(); }
    }
  }
  form.addEventListener('submit', async event => {
    event.preventDefault();
    if (loading || saving || disposed) return;
    const text = draft.value, token = ++operation;
    saving = true; saveFailed = false; message('正在保存…'); controls();
    try {
      const api = client();
      // Read just before writing so other, unknown state fields are retained.
      const latest = validState(await api.get());
      if (disposed || token !== operation) return;
      await api.set({ ...latest, draft: text });
      if (disposed || token !== operation) return;
      savedDraft = text; readFailed = false;
      message(draft.value === text ? '已保存' : '先前内容已保存，当前输入尚未保存。');
    } catch (error) {
      if (disposed || token !== operation) return;
      saveFailed = true; message('保存失败，输入已保留。' + errorText(error), true);
    } finally {
      if (!disposed && token === operation) { saving = false; controls(); }
    }
  });
  draft.addEventListener('input', () => {
    edited = true;
    if (!loading && !saving) { saveFailed = false; unsavedStatus(); controls(); }
  });
  retry.addEventListener('click', load);
  window.addEventListener('pagehide', () => { disposed = true; operation++; controls(); });
  load();
})();
