defineWidget({ render(context) { return { title: context.settings.title || '我的照片', value: context.settings.message || '留住这一刻', symbol: 'photo' }; } });
