function petState(raw) {
  const value = raw && typeof raw === 'object' ? raw : {};
  const previous = value.pets === undefined ? value.petCount : value.pets;
  return {
    schemaVersion: 1,
    pets: Number.isSafeInteger(previous) && previous >= 0 ? Math.min(previous, 999999) : 0,
    asleep: value.asleep === true
  };
}

defineWidget({
  render(context) {
    const state = petState(context.state);
    const name = String(context.settings.name || '小橘').slice(0, 30);
    return {
      title: name, compactTitle: '小猫', value: state.asleep ? '睡着啦' : '陪我玩',
      subtitle: state.pets ? '摸摸 ' + state.pets + ' 次' : '点一下，打个招呼', symbol: 'pawprint.fill',
      surface: {
        id: 'petScene', kind: 'column', alignment: 'center', spacing: 12, padding: 20,
        fontDesign: 'rounded', background: { kind: 'solid', color: '#F5EADB', foreground: 'dark' },
        children: [
          { id: 'eyebrow', kind: 'text', text: 'FOUNDATION / 02', fontDesign: 'monospaced', fontSize: 10, style: 'secondary' },
          { id: 'name', kind: 'text', text: name + '的小角落', fontSize: 22, weight: 'semibold' },
          { id: 'pet', kind: 'image', image: 'asset:cat', imageFit: 'contain', pixelated: true,
            height: 185, label: state.asleep ? '点击叫醒小猫' : '摸摸小猫', event: 'pet',
            imageSequence: { columns: 4, rows: 1, frames: state.asleep ? [2] : [0, 1, 0, 3], frameMilliseconds: state.asleep ? 1000 : 350, loop: !state.asleep } },
          { id: 'mood', kind: 'text', text: state.asleep ? '呼噜呼噜……' : state.pets ? '今天又多了一次陪伴。' : '还没打过招呼，点点小猫试试。', fontSize: 13 },
          { id: 'counter', kind: 'text', text: '摸摸 ' + state.pets + ' 次 · 只属于当前实例', style: 'secondary', fontSize: 11 },
          { id: 'sleep', kind: 'button', label: state.asleep ? '叫醒小猫' : '让它睡一会', event: 'toggleSleep', variant: 'quiet' }
        ]
      }
    };
  },
  onEvent(event, context) {
    const state = petState(context.state);
    if (event.origin !== 'action') return {};
    if (event.id === 'pet') return { state: { ...state, pets: Math.min(999999, state.pets + 1), asleep: false } };
    if (event.id === 'toggleSleep') return { state: { ...state, asleep: !state.asleep } };
    return {};
  }
});
