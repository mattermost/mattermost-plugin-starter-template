// Copyright (c) 2015-present Mattermost, Inc. All Rights Reserved.
// See LICENSE.txt for license information.

// Compass tokens are declared in cascade layers, so this is safe to load next to the host's
// copy. Never import '@mattermost/compass-ui/styles/standalone' here: it overrides the user's theme.
import '@mattermost/compass-ui/styles';

import manifest from 'manifest';

import type {PluginRegistry} from 'types/mattermost-webapp';

export default class Plugin {
    public async initialize(registry: PluginRegistry) {
        registry.registerPostDropdownMenuAction({
            text: 'Create GitLab Issue',

            // TODO: implement the GitLab issue action once the post context is available.
            action: () => undefined,
            filter: () => true,
        });

        registry.registerPostDropdownMenuAction({
            text: 'Create ADR',

            // TODO: implement the ADR action.
            action: () => undefined,
            filter: () => true,
        });
    }
}

declare global {
    interface Window {
        registerPlugin(pluginId: string, plugin: Plugin): void;
    }
}

window.registerPlugin(manifest.id, new Plugin());
