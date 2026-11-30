function galleryState(raw) {
  const value = raw && typeof raw === 'object' ? raw : {};
  return {
    schemaVersion: 1,
    palette: value.palette === 'forest' || value.theme === 'forest' ? 'forest' : 'sand',
    visits: Number.isSafeInteger(value.visits) && value.visits >= 0 ? value.visits : 0
  };
}

defineWidget({
  render(context) {
    const state = galleryState(context.state);
    const forest = state.palette === 'forest';
    return {
      title: '图文与外观', compactTitle: '图文', value: forest ? '林间' : '暖沙',
      subtitle: '图片 · 渐变 · 字体', symbol: 'photo.on.rectangle', image: 'asset:landscape',
      coverText: { caption: '本机技术样例', value: forest ? '林间' : '暖沙' },
      surface: {
        id: 'gallery', kind: 'column', spacing: 14, padding: 20,
        background: { kind: 'gradient', color: forest ? '#E0EBDD' : '#F7EFDF',
          secondaryColor: forest ? '#F1F4EA' : '#E6ECDF', foreground: 'dark' },
        children: [
          { id: 'eyebrow', kind: 'text', text: 'FOUNDATION / 01', fontDesign: 'monospaced', fontSize: 10, style: 'secondary' },
          { id: 'scene', kind: 'column', height: 190, padding: 18, spacing: 6, cornerRadius: 18,
            background: { kind: 'image', image: 'asset:landscape', imageFit: 'cover', foreground: 'dark' },
            children: [
              { id: 'heading', kind: 'text', text: '把风景留在桌面', fontDesign: 'serif', fontSize: 26, weight: 'semibold' },
              { id: 'caption', kind: 'text', text: '同一套原生容器，不同的内容与排版。', fontDesign: 'rounded', fontSize: 12 }
            ] },
          { id: 'palette', kind: 'segmented', label: '包内配色', event: 'choosePalette', items: [
            { id: 'sand', title: '暖沙', selected: !forest },
            { id: 'forest', title: '林间', selected: forest }
          ] },
          { id: 'description', kind: 'text', text: '这张图和背景随组件包交付。包内配色独立保存，顶部卡片的个人外观继续由宿主管理。',
            fontSize: 12, fontDesign: 'system' },
          { id: 'remember', kind: 'button', label: '记录一次来访', event: 'visit', variant: 'primary' },
          { id: 'visits', kind: 'text', text: state.visits ? '已记录 ' + state.visits + ' 次来访' : '还没有来访记录，点击后会保存到当前实例。', style: 'secondary', fontSize: 11 }
        ]
      }
    };
  },
  onEvent(event, context) {
    const state = galleryState(context.state);
    if (event.id === 'choosePalette' && ['sand', 'forest'].includes(event.value)) return { state: { ...state, palette: event.value } };
    if (event.id === 'visit' && event.origin === 'action') return { state: { ...state, visits: Math.min(999999, state.visits + 1) } };
    return {};
  }
});
