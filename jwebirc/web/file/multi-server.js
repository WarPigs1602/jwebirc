class MultiServerController {
    constructor(form) {
        this.form = form;
        const selector = document.querySelector('.multi-server-selector');
        this.maxConnections = parseInt(selector && selector.dataset.maxConnections, 10) || 3;
        this.maxSavedServers = parseInt(selector && selector.dataset.maxSavedServers, 10) || 10;
        this.customAvailable = !!document.getElementById('customServer');
        this.choices = Array.from(form.querySelectorAll('[data-server-choice]:not([data-server-choice="custom"])'));
        this.profileList = Array.isArray(window.jwebircServerProfiles) ? window.jwebircServerProfiles : [];
        this.savedServers = [];
        this.selectedSavedIds = new Set();
        this.storageAvailable = true;
        this.storageSnapshot = null;
        this.loginSettings = {};
        this.loginSettingsSnapshot = null;
        this.loginSettingsAvailable = true;
        this.jobs = [];
        this.isConnecting = false;
        this.captchaWidgetOrigin = null;
        this.lastActiveConnectionId = null;
        this.rememberedActiveServer = null;
        this.rememberedServerSelection = null;
        this.selectionStorageAvailable = true;
    }

    initialize() {
        this.loadLoginSettings();
        window.addEventListener('jwebirc:languageChanged', () => {
            this.updateSidebarTranslations();
            const panel = document.getElementById('multiServerAddPanel');
            if (panel) {
                this.populateAddServerPanel(panel);
                const editor = panel.querySelector('[data-login-editor]');
                if (!editor.hidden) {
                    editor.querySelector('[data-login-editor-title]').textContent =
                        `${this.text('Login settings', 'Anmeldung', 'server.loginSettings')}: ${editor.dataset.serverLabel}`;
                }
            }
            this.syncFrameLanguages();
        });
        window.addEventListener('storage', (event) => {
            if (event.key !== 'jwebirc_server_login_settings' && event.key !== null) return;
            const editor = document.querySelector('[data-login-editor]');
            if (editor && !editor.hidden) {
                editor.hidden = true;
                editor.querySelector('[data-login-password]').value = '';
                alert(this.text('Login settings changed in another tab. Please edit again.',
                    'Die Anmeldedaten wurden in einem anderen Tab geändert. Bitte erneut bearbeiten.'));
            }
            this.loadLoginSettings();
            this.updateLimit();
        });
        if (this.customAvailable) {
            this.loadSavedServers(true);
            window.addEventListener('storage', (event) => {
                if (event.key !== 'jwebirc_saved_servers' && event.key !== null) return;
                const panel = document.getElementById('multiServerAddPanel');
                const editor = panel.querySelector('[data-server-editor]');
                this.closeLoginEditor(panel);
                if (editor && !editor.hidden) {
                    editor.hidden = true;
                    alert(this.text('Server settings changed in another tab. Please edit again.',
                        'Die Servereinstellungen wurden in einem anderen Tab geändert. Bitte erneut bearbeiten.'));
                }
                this.loadSavedServers();
                this.selectedSavedIds = new Set(this.savedServers
                    .filter((server) => this.selectedSavedIds.has(server.id)).map((server) => server.id));
                if (!panel.hidden) this.populateAddServerPanel(panel);
                this.updateLimit();
            });
        }
        if (this.customAvailable) {
            this.loadServerSelection();
        }
        if (this.rememberedServerSelection === null) {
            this.rememberedServerSelection = this.selectedServers().map((server) => this.selectionKey(server));
        }
        document.body.appendChild(this.createAddServerPanel());
        const loginManage = document.querySelector('[data-login-manage-servers]');
        if (loginManage) {
            loginManage.addEventListener('click', () => this.toggleServerPanel());
        }
        document.querySelectorAll('a[href="about.jsp"]').forEach((link) => {
            link.addEventListener('click', (event) => {
                event.preventDefault();
                this.showAbout();
            });
        });
        const loginAbout = document.querySelector('[data-login-about]');
        if (loginAbout) {
            loginAbout.addEventListener('click', () => this.showAbout());
        }
        const returnChat = document.querySelector('[data-return-chat]');
        if (returnChat) {
            returnChat.addEventListener('click', () => {
                const last = this.lastActiveConnectionId && document.getElementById(`frame-${this.lastActiveConnectionId}`);
                const first = document.querySelector('[data-connection-node]');
                if (last) this.activate(this.lastActiveConnectionId);
                else if (first) this.activate(first.dataset.connectionNode);
            });
        }
        this.choices.forEach((choice) => choice.addEventListener('change', () => {
            this.saveServerSelection();
            this.updateLimit();
        }));
        this.form.addEventListener('submit', (event) => this.submit(event), true);
        this.updateLimit();
    }

    text(en, de, key, replacements) {
        if (key && typeof window.jwebircTranslate === 'function') {
            return window.jwebircTranslate(key, replacements);
        }
        return document.documentElement.lang === 'de' ? de : en;
    }

    loginSettingsKey(server) {
        return JSON.stringify([server.savedId || server.id, server.host.toLowerCase(), String(Number(server.port)), server.tls]);
    }

    loadLoginSettings() {
        try {
            const raw = localStorage.getItem('jwebirc_server_login_settings');
            const settings = raw === null ? {} : JSON.parse(raw);
            if (!settings || typeof settings !== 'object' || Array.isArray(settings)
                    || Object.values(settings).some((item) => !item || typeof item !== 'object'
                        || typeof item.nick !== 'string' || typeof item.channel !== 'string'
                        || typeof item.useSasl !== 'boolean' || typeof item.username !== 'string'
                        || typeof item.password !== 'string'
                        || !['PLAIN', 'SCRAM-SHA-256', 'SCRAM-SHA-512'].includes(item.mechanism))) {
                throw new Error('Invalid server login settings');
            }
            this.loginSettings = settings;
            this.loginSettingsSnapshot = raw;
        } catch (error) {
            this.loginSettingsAvailable = false;
            console.error('Could not load server login settings:', error);
            alert(this.text('Server login settings could not be loaded. They will not be overwritten.',
                'Server-Anmeldedaten konnten nicht geladen werden. Sie werden nicht überschrieben.'));
        }
    }

    saveLoginSettings(settings) {
        if (!this.loginSettingsAvailable) {
            alert(this.text('Browser storage is unavailable.', 'Der Browserspeicher ist nicht verfügbar.'));
            return false;
        }
        try {
            if (localStorage.getItem('jwebirc_server_login_settings') !== this.loginSettingsSnapshot) {
                alert(this.text('Login settings changed in another tab. Reload before saving.',
                    'Die Anmeldedaten wurden in einem anderen Tab geändert. Bitte vor dem Speichern neu laden.'));
                return false;
            }
            const raw = JSON.stringify(settings);
            localStorage.setItem('jwebirc_server_login_settings', raw);
            this.loginSettingsSnapshot = raw;
            this.loginSettings = settings;
            return true;
        } catch (error) {
            console.error('Could not save server login settings:', error);
            alert(this.text('Could not save server login settings.', 'Die Server-Anmeldedaten konnten nicht gespeichert werden.'));
            return false;
        }
    }

    loadSavedServers(migrateLegacy = false) {
        try {
            const raw = localStorage.getItem('jwebirc_saved_servers');
            const stored = raw === null ? [] : JSON.parse(raw);
            if (!Array.isArray(stored) || stored.some((server) => !server
                    || typeof server.id !== 'string'
                    || !/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(server.id)
                    || typeof server.label !== 'string'
                    || typeof server.host !== 'string' || typeof server.port !== 'string'
                    || typeof server.tls !== 'boolean'
                    || !this.validServer(server))
                    || new Set(stored.map((server) => server.id)).size !== stored.length
                    || new Set(stored.map((server) => this.profileKey({ ...server, custom: true }))).size !== stored.length) {
                throw new Error('Invalid saved server data');
            }
            this.savedServers = stored.map((server) => ({
                id: server.id, label: server.label, host: server.host,
                port: server.port, tls: server.tls
            }));
            this.storageSnapshot = raw;
            if (migrateLegacy && raw === null) {
                const legacyRaw = localStorage.getItem('jwebirc_custom_server');
                if (legacyRaw !== null) {
                    let legacy;
                    try {
                        legacy = JSON.parse(legacyRaw);
                    } catch (error) {
                        console.warn('Could not migrate custom IRC server settings:', error);
                    }
                    const server = {
                        id: this.createUuid(), label: this.text('Custom server', 'Eigener Server'),
                        host: legacy && legacy.host, port: legacy && legacy.port, tls: !!(legacy && legacy.tls === true)
                    };
                    if (typeof server.host === 'string' && typeof server.port === 'string' && this.validServer(server)) {
                        server.port = String(Number(server.port));
                        if (!this.saveServers([server])) this.storageAvailable = false;
                    } else {
                        console.warn('Could not migrate invalid custom IRC server settings.');
                    }
                }
            }
        } catch (error) {
            this.storageAvailable = false;
            console.error('Could not load saved IRC servers:', error);
            alert(this.text('Saved servers could not be loaded. Browser storage will not be overwritten.',
                'Gespeicherte Server konnten nicht geladen werden. Der Browserspeicher wird nicht überschrieben.'));
        }
    }

    validServer(server) {
        return server.label.trim().length > 0 && server.label.length <= 80
            && server.host.length <= 253 && /^[A-Za-z0-9.:-]+$/.test(server.host)
            && /^\d+$/.test(server.port) && Number(server.port) >= 1 && Number(server.port) <= 65535;
    }

    saveServers(servers) {
        if (!this.storageAvailable) {
            alert(this.text('Browser storage is unavailable.', 'Der Browserspeicher ist nicht verfügbar.'));
            return false;
        }
        try {
            if (localStorage.getItem('jwebirc_saved_servers') !== this.storageSnapshot) {
                alert(this.text('Server settings changed in another tab. Reload the page before saving.',
                    'Die Servereinstellungen wurden in einem anderen Tab geändert. Vor dem Speichern die Seite neu laden.'));
                return false;
            }
            const serialized = JSON.stringify(servers);
            localStorage.setItem('jwebirc_saved_servers', serialized);
            this.storageSnapshot = serialized;
            this.savedServers = servers;
            return true;
        } catch (error) {
            console.error('Could not save IRC servers:', error);
            alert(this.text('Could not save servers in this browser.',
                'Die Server konnten in diesem Browser nicht gespeichert werden.'));
            return false;
        }
    }

    updateLimit() {
        const shell = document.getElementById('multiServerShell');
        const activeNodes = shell ? Array.from(shell.querySelectorAll('[data-connection-node]')) : [];
        const activeKeys = new Set(activeNodes.map((node) => node.dataset.profileKey));
        const hasActiveConnections = activeNodes.length > 0;
        const serverListCount = shell && shell.querySelector('[data-server-list-count]');
        if (serverListCount) serverListCount.textContent = String(activeNodes.length);
        const emptyServerList = shell && shell.querySelector('[data-empty-server-list]');
        if (emptyServerList) emptyServerList.hidden = hasActiveConnections;
        document.body.classList.toggle('multi-server-has-connections', hasActiveConnections);
        const returnChat = document.querySelector('[data-return-chat]');
        if (returnChat) returnChat.hidden = !hasActiveConnections;
        const serverSelector = document.querySelector('.multi-server-selector');
        if (serverSelector) {
            serverSelector.hidden = true;
        }
        const customChoice = document.getElementById('customServer');
        const customServerSection = customChoice ? customChoice.closest('.form-section') : null;
        if (customServerSection) {
            customServerSection.hidden = true;
            customServerSection.style.display = 'none';
        }
        const selectedNew = this.selectedServers()
            .filter((server) => !activeKeys.has(this.profileKey(server))).length;
        const selected = activeNodes.length + selectedNew;
        const counter = document.getElementById('serverSelectionCount');
        if (counter) {
            counter.textContent = `${selected}/${this.maxConnections}`;
        }
        this.choices.forEach((choice) => {
            choice.disabled = !choice.checked && selected >= this.maxConnections;
        });
        document.querySelectorAll('[data-server-selection-count]').forEach((count) => {
            count.textContent = `${selected}/${this.maxConnections}`;
        });
        const selectedNames = this.form.querySelector('[data-selected-server-names]');
        const noSelectedServers = this.form.querySelector('[data-no-selected-servers]');
        if (selectedNames && noSelectedServers) {
            const servers = this.selectedServers();
            selectedNames.textContent = servers.map((server) => server.label).join(', ');
            noSelectedServers.hidden = servers.length > 0;
        }
        const addServerButton = document.querySelector('[data-multi-add-server]');
        if (addServerButton) {
            addServerButton.disabled = this.isConnecting;
        }
        const mechanismGroup = document.getElementById('saslMechanismGroup');
        if (mechanismGroup) {
            mechanismGroup.style.display = this.selectedSavedIds.size ? 'block' : 'none';
        }
        const nickInput = document.getElementById('nickInput');
        if (nickInput) {
            const servers = this.selectedServers();
            nickInput.required = !servers.length || servers.some((server) => {
                const settings = this.loginSettings[this.loginSettingsKey(server)];
                return !settings || !settings.nick;
            });
        }
        this.updateAddServerSelectionLimit();
    }

    selectedServers() {
        if (!this.customAvailable) {
            return this.profileList.filter((profile) => profile.id === 'default');
        }
        const profiles = this.choices.filter((choice) => choice.checked).map((choice) => {
            return this.profileList.find((profile) => profile.id === choice.value);
        }).filter(Boolean);
        const saved = this.savedServers.filter((server) => this.selectedSavedIds.has(server.id))
            .map((server) => ({ ...server, port: String(Number(server.port)), savedId: server.id, id: 'custom', custom: true }));
        return profiles.concat(saved);
    }

    profileKey(server) {
        return server.custom ? `custom:${server.host.toLowerCase()}:${Number(server.port)}:${server.tls}` : server.id;
    }

    selectionKey(server) {
        return server.savedId ? `saved:${server.savedId}` : `profile:${server.id}`;
    }

    loadServerSelection() {
        try {
            const raw = localStorage.getItem('jwebirc_server_selection');
            if (raw === null) return;
            const selection = JSON.parse(raw);
            if (!selection || !Array.isArray(selection.servers)
                    || selection.servers.some((key) => typeof key !== 'string')
                    || (selection.active !== null && typeof selection.active !== 'string')) {
                throw new Error('Invalid server selection');
            }
            const available = new Set([
                ...this.choices.map((choice) => `profile:${choice.value}`),
                ...this.savedServers.map((server) => `saved:${server.id}`)
            ]);
            const selected = [...new Set(selection.servers)].filter((key) => available.has(key));
            if (selected.length > this.maxConnections && selected.includes(selection.active)) {
                selected.splice(selected.indexOf(selection.active), 1);
                selected.unshift(selection.active);
            }
            const limited = new Set(selected.slice(0, this.maxConnections));
            this.choices.forEach((choice) => { choice.checked = limited.has(`profile:${choice.value}`); });
            this.selectedSavedIds = new Set(this.savedServers
                .filter((server) => limited.has(`saved:${server.id}`)).map((server) => server.id));
            this.rememberedServerSelection = Array.from(limited);
            this.rememberedActiveServer = limited.has(selection.active) ? selection.active : null;
        } catch (error) {
            this.selectionStorageAvailable = false;
            console.error('Could not load server selection:', error);
        }
    }

    saveServerSelection(updateSelection = true) {
        if (!this.customAvailable || !this.selectionStorageAvailable) return;
        try {
            if (updateSelection) {
                this.rememberedServerSelection = this.selectedServers().map((server) => this.selectionKey(server));
            }
            localStorage.setItem('jwebirc_server_selection', JSON.stringify({
                servers: this.rememberedServerSelection,
                active: this.rememberedActiveServer
            }));
        } catch (error) {
            this.selectionStorageAvailable = false;
            console.error('Could not save server selection:', error);
        }
    }

    validateServerLogins(servers) {
        if (!this.loginSettingsAvailable) {
            alert(this.text('Server login settings are unavailable. Reload or restore browser storage before connecting.',
                'Server-Anmeldedaten sind nicht verfügbar. Bitte Seite neu laden oder den Browserspeicher wiederherstellen.'));
            return false;
        }
        if (servers.some((server) => server.custom)
                && typeof window.clearRestoredChannelForCustomServer === 'function') {
            window.clearRestoredChannelForCustomServer();
        }
        const nickInput = document.getElementById('nickInput');
        for (const server of servers) {
            const settings = this.loginSettings[this.loginSettingsKey(server)];
            const nick = settings && settings.nick ? settings.nick : nickInput.value.trim();
            if (!nick || !nickInput.validity.valid && !(settings && settings.nick)) {
                alert(this.text(`Enter a valid nickname for ${server.label}.`,
                    `Bitte einen gültigen Nickname für ${server.label} eingeben.`));
                return false;
            }
            if (settings && settings.useSasl && document.getElementById('useSaslAuth')
                    && (!settings.username || !settings.password)) {
                alert(this.text(`Enter SASL credentials for ${server.label} in its login settings.`,
                    `Bitte SASL-Zugangsdaten für ${server.label} in den Anmeldeeinstellungen eingeben.`));
                return false;
            }
        }
        return true;
    }

    applyPersistentLogin(settings) {
        if (settings.nick) document.getElementById('nickInput').value = settings.nick;
        document.getElementById('channelInput').value = settings.channel;
        const useSasl = document.getElementById('useSaslAuth');
        if (useSasl) {
            useSasl.checked = settings.useSasl;
            document.getElementById('saslUsername').value = settings.username;
            document.getElementById('saslPassword').value = settings.password;
            let mechanism = document.getElementById('saslMechanism');
            if (!mechanism) {
                mechanism = document.createElement('input');
                mechanism.type = 'hidden';
                mechanism.name = 'saslMechanism';
                mechanism.id = 'saslMechanism';
                this.form.appendChild(mechanism);
            }
            mechanism.value = settings.mechanism;
        }
    }

    submit(event) {
        const servers = this.selectedServers();
        const customServer = servers.find((server) => server.custom);
        if (!this.validateServerLogins(servers)) {
            event.preventDefault();
            return;
        }
        const persistentConnection = document.getElementById('persistentConnection');
        if (persistentConnection && persistentConnection.checked) {
            if (servers.length !== 1 || !['default', 'custom'].includes(servers[0].id)) {
                event.preventDefault();
                alert('Persistent mode supports one default or custom server at a time.');
                return;
            }
            if (this.customAvailable) {
                document.getElementById('customServer').checked = !!customServer;
                if (customServer) {
                    document.getElementById('customServerHost').value = customServer.host;
                    document.getElementById('customServerPort').value = customServer.port;
                    document.getElementById('customServerTls').checked = customServer.tls;
                }
            }
            const settings = this.loginSettings[this.loginSettingsKey(servers[0])];
            if (settings) {
                this.applyPersistentLogin(settings);
            }
            return;
        }
        event.preventDefault();
        this.startConnections(servers);
    }

    startConnections(servers) {
        if (this.isConnecting) {
            alert('The selected servers are still connecting.');
            return;
        }
        window.jwebircMultiSubmitting = true;
        if (!servers.length || servers.length > this.maxConnections) {
            alert(`Select between 1 and ${this.maxConnections} servers.`);
            setTimeout(() => { window.jwebircMultiSubmitting = false; }, 0);
            return;
        }
        if (!this.validateServerLogins(servers)) {
            window.jwebircMultiSubmitting = false;
            return;
        }

        const captchaEnabled = typeof window.captchaEnabled !== 'undefined' && window.captchaEnabled;
        const captchaType = window.captchaType || '';
        if (captchaEnabled && (captchaType === 'RECAPTCHA_V3' || captchaType === 'RECAPTCHA_ENTERPRISE')) {
            this.closeAddServerPanel();
            const execute = captchaType === 'RECAPTCHA_ENTERPRISE'
                ? (callback) => grecaptcha.enterprise.ready(callback)
                : (callback) => grecaptcha.ready(callback);
            execute(() => {
                const request = captchaType === 'RECAPTCHA_ENTERPRISE'
                    ? grecaptcha.enterprise.execute(window.captchaSiteKey, { action: 'login' })
                    : grecaptcha.execute(window.captchaSiteKey, { action: 'login' });
                request.then((token) => this.launch(servers, token)).catch((error) => {
                    window.jwebircMultiSubmitting = false;
                    console.error('Could not complete CAPTCHA:', error);
                    alert('CAPTCHA verification could not be completed. Please try again.');
                });
            });
            return;
        }

        const tokenField = document.getElementById('captchaToken');
        const token = tokenField ? tokenField.value : '';
        if (captchaEnabled && !token) {
            const translate = window.jwebircTranslate || (() => 'Please complete the CAPTCHA verification.');
            alert(translate('login.captchaComplete'));
            setTimeout(() => { window.jwebircMultiSubmitting = false; }, 0);
            return;
        }
        this.closeAddServerPanel();
        this.launch(servers, token);
    }

    launch(servers, captchaToken) {
        if (this.isConnecting) {
            alert('The selected servers are still connecting.');
            setTimeout(() => { window.jwebircMultiSubmitting = false; }, 0);
            return;
        }
        const shell = this.ensureShell();
        const tree = shell.querySelector('.multi-server-tree');
        const frames = shell.querySelector('.multi-server-frames');
        const loginButton = shell.querySelector('[data-multi-login]');
        const activeNodes = Array.from(tree.querySelectorAll('[data-connection-node]'));
        const activeKeys = new Set(activeNodes.map((node) => node.dataset.profileKey));
        const newServers = servers.filter((server) => !activeKeys.has(this.profileKey(server)));
        if (activeNodes.length + newServers.length > this.maxConnections) {
            alert(`You can have at most ${this.maxConnections} active server connections.`);
            setTimeout(() => { window.jwebircMultiSubmitting = false; }, 0);
            return;
        }
        if (!newServers.length) {
            this.activate(activeNodes[0].dataset.connectionNode);
            window.jwebircMultiSubmitting = false;
            return;
        }
        this.jobs = [];
        this.isConnecting = true;

        const batchId = this.createUuid();
        const batchConnections = newServers.map(() => this.createUuid());
        newServers.forEach((server, index) => {
            const connectionId = batchConnections[index];
            const frameName = `irc-connection-${connectionId}`;
            const node = document.createElement('li');
            node.className = 'multi-server-tree-node';
            node.dataset.connectionNode = connectionId;
            node.dataset.profileKey = this.profileKey(server);
            node.dataset.selectionKey = this.selectionKey(server);
            const serverButton = document.createElement('button');
            serverButton.type = 'button';
            serverButton.className = 'multi-server-node-button';
            serverButton.textContent = server.label;
            serverButton.title = server.label;
            serverButton.addEventListener('click', () => this.activate(connectionId));
            node.appendChild(serverButton);

            const disconnectButton = document.createElement('button');
            disconnectButton.type = 'button';
            disconnectButton.className = 'multi-server-disconnect';
            disconnectButton.disabled = true;
            disconnectButton.title = this.text('Disconnect', 'Trennen', 'server.disconnect');
            disconnectButton.textContent = disconnectButton.title;
            disconnectButton.setAttribute('aria-label', `${disconnectButton.title}: ${server.label}`);
            disconnectButton.addEventListener('click', () => this.removeConnection(connectionId));
            node.appendChild(disconnectButton);

            tree.appendChild(node);

            const frame = document.createElement('iframe');
            frame.className = 'multi-server-frame';
            frame.name = frameName;
            frame.id = `frame-${connectionId}`;
            frame.title = `${server.label} chat`;
            frame.addEventListener('load', () => this.listenForFrameLanguage(frame));
            frames.appendChild(frame);

            this.jobs.push({
                server, connectionId, frame, node, batchId,
                loginSettings: this.loginSettings[this.loginSettingsKey(server)],
                batchConnections: batchConnections.join(','),
                batchSize: newServers.length, captchaToken
            });
        });

        loginButton.setAttribute('aria-current', 'false');
        const rememberedJob = this.jobs.find((job) => this.selectionKey(job.server) === this.rememberedActiveServer);
        this.activate((rememberedJob || this.jobs[0]).connectionId);
        this.updateLimit();
        document.body.classList.add('multi-server-active');
        this.showNextJob();
    }

    showNextJob() {
        const job = this.jobs.shift();
        if (!job) {
            this.isConnecting = false;
            window.jwebircMultiSubmitting = false;
            this.updateLimit();
            return;
        }
        const form = document.createElement('form');
        form.method = 'POST';
        const targetUrl = new URL(window.location.href);
        targetUrl.searchParams.delete('connect');
        targetUrl.searchParams.set('connectionId', job.connectionId);
        form.action = `${targetUrl.pathname}${targetUrl.search}`;
        form.target = job.frame.name;
        form.hidden = true;

        const settings = job.loginSettings;
        const excluded = new Set([
            'connect', 'serverChoice', 'customServer', 'customServerHost',
            'customServerPort', 'customServerTls', 'saslMechanism',
            'persistentConnection', 'persistentUsername', 'persistentPassword',
            'captchaToken', 'connectionId', 'serverProfile', 'multiBatchId',
            'multiBatchConnections', 'multiBatchSize'
        ]);
        if (settings) {
            ['nick', 'channel', 'useSasl', 'saslUsername', 'saslPassword'].forEach((name) => excluded.add(name));
        }
        for (const [name, value] of new FormData(this.form).entries()) {
            if (excluded.has(name)) {
                continue;
            }
            this.addField(form, name, value);
        }
        this.addField(form, 'connect', 'true');
        this.addField(form, 'connectionId', job.connectionId);
        this.addField(form, 'serverProfile', job.server.id);
        this.addField(form, 'multiBatchId', job.batchId);
        this.addField(form, 'multiBatchConnections', job.batchConnections);
        this.addField(form, 'multiBatchSize', String(job.batchSize));
        this.addField(form, 'captchaToken', job.captchaToken || '');
        if (settings) {
            this.addField(form, 'nick', settings.nick || document.getElementById('nickInput').value);
            this.addField(form, 'channel', settings.channel);
            if (settings.useSasl && document.getElementById('useSaslAuth')) {
                this.addField(form, 'useSasl', 'true');
                this.addField(form, 'saslUsername', settings.username);
                this.addField(form, 'saslPassword', settings.password);
                this.addField(form, 'saslMechanism', settings.mechanism);
            }
        }
        if (job.server.custom) {
            this.addField(form, 'customServer', 'true');
            this.addField(form, 'customServerHost', job.server.host);
            this.addField(form, 'customServerPort', job.server.port);
            if (job.server.tls) {
                this.addField(form, 'customServerTls', 'true');
            }
            const mechanism = document.getElementById('saslMechanism');
            if (mechanism && !settings) {
                this.addField(form, 'saslMechanism', mechanism.value);
            }
        }

        document.body.appendChild(form);
        const handleFrameLoad = () => {
            try {
                if (job.frame.contentWindow.location.href === 'about:blank') {
                    return;
                }
            } catch (error) {
                if (error.name !== 'SecurityError') {
                    throw error;
                }
            }
            job.frame.removeEventListener('load', handleFrameLoad);
            const disconnect = job.node.querySelector('.multi-server-disconnect');
            if (disconnect) {
                disconnect.disabled = false;
            }
            form.remove();
            this.showNextJob();
        };
        job.frame.addEventListener('load', handleFrameLoad);
        form.submit();
    }

    listenForFrameLanguage(frame) {
        try {
            const frameWindow = frame.contentWindow;
            if (frameWindow.location.href === 'about:blank' || frameWindow.location.origin !== window.location.origin) return;
            if (frameWindow.jwebircI18n && frameWindow.jwebircSetLanguage && window.jwebircI18n
                    && frameWindow.jwebircI18n.currentLanguage !== window.jwebircI18n.currentLanguage) {
                frameWindow.jwebircSetLanguage(window.jwebircI18n.currentLanguage);
            }
            frameWindow.addEventListener('jwebirc:languageChanged', (event) => {
                const lang = event.detail && event.detail.lang;
                if (lang && window.jwebircSetLanguage
                        && window.jwebircI18n && window.jwebircI18n.currentLanguage !== lang) {
                    window.jwebircSetLanguage(lang);
                }
            });
        } catch (error) {
            if (error.name !== 'SecurityError') throw error;
        }
    }

    syncFrameLanguages() {
        document.querySelectorAll('.multi-server-frame').forEach((frame) => {
            try {
                const frameWindow = frame.contentWindow;
                if (frameWindow.location.origin === window.location.origin
                        && frameWindow.jwebircI18n && frameWindow.jwebircSetLanguage
                        && frameWindow.jwebircI18n.currentLanguage !== window.jwebircI18n.currentLanguage) {
                    frameWindow.jwebircSetLanguage(window.jwebircI18n.currentLanguage);
                }
            } catch (error) {
                if (error.name !== 'SecurityError') throw error;
            }
        });
    }

    addField(form, name, value) {
        const input = document.createElement('input');
        input.type = 'hidden';
        input.name = name;
        input.value = String(value);
        form.appendChild(input);
    }

    ensureShell() {
        let shell = document.getElementById('multiServerShell');
        if (shell) {
            return shell;
        }
        shell = document.createElement('section');
        shell.id = 'multiServerShell';
        shell.setAttribute('aria-label', this.text('IRC servers', 'IRC-Server', 'nav.ircServers'));

        const sidebar = document.createElement('nav');
        sidebar.className = 'multi-server-sidebar';
        sidebar.setAttribute('aria-label', this.text('Server navigation', 'Servernavigation', 'nav.serverNavigation'));
        const loginButton = document.createElement('button');
        loginButton.type = 'button';
        loginButton.className = 'multi-server-login-node';
        loginButton.dataset.multiLogin = '';
        loginButton.textContent = this.text('Login', 'Anmelden', 'nav.login');
        loginButton.addEventListener('click', () => {
            document.body.classList.remove('multi-server-active');
            loginButton.setAttribute('aria-current', 'page');
            const addServerButton = shell.querySelector('[data-multi-add-server]');
            if (addServerButton) {
                addServerButton.setAttribute('aria-expanded', 'false');
                addServerButton.removeAttribute('aria-current');
            }
            const addPanel = document.getElementById('multiServerAddPanel');
            if (addPanel) {
                this.closeAddServerPanel();
                this.resetCaptchaForAdditionalLogin();
            }
            shell.querySelectorAll('[data-connection-node] .multi-server-node-button')
                .forEach((button) => button.removeAttribute('aria-current'));
        });
        sidebar.appendChild(loginButton);

        const aboutButton = document.createElement('button');
        aboutButton.type = 'button';
        aboutButton.className = 'multi-server-about-button';
        aboutButton.dataset.multiAbout = '';
        aboutButton.textContent = this.text('About', 'Info', 'login.about');
        aboutButton.addEventListener('click', () => {
            const aboutFrame = document.getElementById('multiServerAboutFrame');
            if (aboutFrame && aboutFrame.classList.contains('active')) {
                this.returnFromAbout();
            } else {
                this.showAbout();
            }
        });
        sidebar.appendChild(aboutButton);

        const addServerButton = document.createElement('button');
        addServerButton.type = 'button';
        addServerButton.className = 'multi-server-add-button server-manage-button';
        addServerButton.dataset.multiAddServer = '';
        const addServerLabel = document.createElement('span');
        addServerLabel.textContent = this.text('Manage servers', 'Server verwalten', 'nav.manageServers');
        const addServerCount = document.createElement('span');
        addServerCount.className = 'server-manage-count';
        addServerCount.dataset.serverSelectionCount = '';
        addServerButton.append(addServerLabel, addServerCount);
        addServerButton.setAttribute('aria-expanded', 'false');
        addServerButton.setAttribute('aria-controls', 'multiServerAddPanel');
        addServerButton.addEventListener('click', () => this.toggleServerPanel());
        if (this.customAvailable) {
            sidebar.appendChild(addServerButton);
        }

        const listHeading = document.createElement('div');
        listHeading.className = 'multi-server-list-heading';
        const listTitle = document.createElement('span');
        listTitle.dataset.i18n = 'server.servers';
        listTitle.textContent = this.text('Servers', 'Server', 'server.servers');
        const listCount = document.createElement('span');
        listCount.dataset.serverListCount = '';
        listCount.setAttribute('aria-hidden', 'true');
        listHeading.append(listTitle, listCount);
        sidebar.appendChild(listHeading);
        const emptyList = document.createElement('p');
        emptyList.className = 'multi-server-list-empty';
        emptyList.dataset.emptyServerList = '';
        emptyList.dataset.i18n = 'server.noneConnected';
        emptyList.textContent = this.text('No servers connected.', 'Keine Server verbunden.', 'server.noneConnected');
        sidebar.appendChild(emptyList);
        const tree = document.createElement('ul');
        tree.className = 'multi-server-tree';
        tree.dataset.i18nAriaLabel = 'server.connections';
        tree.setAttribute('aria-label', this.text('Server connections', 'Serververbindungen', 'server.connections'));
        tree.addEventListener('keydown', (event) => {
            if (!event.target.matches('.multi-server-node-button')) return;
            const buttons = Array.from(tree.querySelectorAll('.multi-server-node-button'));
            const index = buttons.indexOf(event.target);
            let nextIndex;
            if (event.key === 'ArrowDown' || event.key === 'ArrowRight') nextIndex = Math.min(index + 1, buttons.length - 1);
            else if (event.key === 'ArrowUp' || event.key === 'ArrowLeft') nextIndex = Math.max(index - 1, 0);
            else if (event.key === 'Home') nextIndex = 0;
            else if (event.key === 'End') nextIndex = buttons.length - 1;
            else return;
            event.preventDefault();
            buttons[nextIndex].focus();
        });
        sidebar.appendChild(tree);
        const frames = document.createElement('div');
        frames.className = 'multi-server-frames';
        shell.appendChild(sidebar);
        shell.appendChild(frames);
        document.body.appendChild(shell);
        this.updateLimit();
        return shell;
    }

    updateSidebarTranslations() {
        const panel = document.getElementById('multiServerAddPanel');
        if (panel) {
            panel.setAttribute('aria-label', this.text('Manage servers', 'Server verwalten', 'nav.manageServers'));
        }
        const shell = document.getElementById('multiServerShell');
        if (!shell) return;
        shell.setAttribute('aria-label', this.text('IRC servers', 'IRC-Server', 'nav.ircServers'));
        const sidebar = shell.querySelector('.multi-server-sidebar');
        if (sidebar) {
            sidebar.setAttribute('aria-label', this.text('Server navigation', 'Servernavigation', 'nav.serverNavigation'));
        }
        const loginButton = shell.querySelector('[data-multi-login]');
        if (loginButton) loginButton.textContent = this.text('Login', 'Anmelden', 'nav.login');
        const aboutButton = shell.querySelector('[data-multi-about]');
        if (aboutButton) aboutButton.textContent = this.text('About', 'Info', 'login.about');
        const manageButton = shell.querySelector('[data-multi-add-server] span');
        if (manageButton) manageButton.textContent = this.text('Manage servers', 'Server verwalten', 'nav.manageServers');
        shell.querySelectorAll('.multi-server-disconnect').forEach((button) => {
            const name = button.parentElement.querySelector('.multi-server-node-button').textContent;
            button.title = this.text('Disconnect', 'Trennen', 'server.disconnect');
            button.textContent = button.title;
            button.setAttribute('aria-label', `${button.title}: ${name}`);
        });
    }

    toggleServerPanel() {
        if (this.isConnecting) {
            return;
        }
        const panel = document.getElementById('multiServerAddPanel');
        if (!panel.hidden) {
            this.closeAddServerPanel();
            return;
        }
        panel.hidden = false;
        document.querySelectorAll('[data-login-manage-servers], [data-multi-add-server]')
            .forEach((button) => button.setAttribute('aria-expanded', 'true'));
        this.populateAddServerPanel(panel);
        if (document.querySelector('[data-connection-node]')) {
            this.moveCaptchaWidget(panel);
            this.resetCaptchaForAdditionalLogin();
        }
    }

    createAddServerPanel() {
        const panel = document.createElement('section');
        panel.id = 'multiServerAddPanel';
        panel.className = 'multi-server-add-panel';
        panel.hidden = true;
        panel.setAttribute('aria-label', this.text('Manage servers', 'Server verwalten', 'nav.manageServers'));
        panel.innerHTML = `
            <div class="multi-server-add-heading">
                <strong data-i18n="nav.manageServers">${this.text('Manage servers', 'Server verwalten', 'nav.manageServers')}</strong>
                <button type="button" class="multi-server-add-close" data-panel-close data-i18n-aria-label="server.close" aria-label="${this.text('Close', 'Schließen', 'server.close')}">×</button>
            </div>
            <p class="multi-server-capacity" data-server-capacity aria-live="polite"></p>
            <p class="multi-server-help" data-i18n="server.selectHelp">${this.text('Select servers to connect. Saving a server does not connect it.',
                'Server zum Verbinden auswählen. Speichern stellt noch keine Verbindung her.', 'server.selectHelp')}</p>
            <fieldset class="multi-server-add-choices">
                <legend data-i18n="server.connected">${this.text('Connected', 'Verbunden', 'server.connected')}</legend>
                <div class="multi-server-connected-list" data-connected-server-list></div>
            </fieldset>
            <fieldset class="multi-server-add-choices">
                <legend data-i18n="server.configuredProfiles">${this.text('Configured profiles (read-only)', 'Vorgegebene Server (schreibgeschützt)', 'server.configuredProfiles')}</legend>
                <div class="multi-server-add-choice-list" data-profile-list></div>
            </fieldset>
            <div data-personal-section></div>
            <section class="multi-server-add-custom-fields" data-login-editor hidden>
                <strong data-login-editor-title></strong>
                <p class="multi-server-help" data-i18n="server.loginHelp">${this.text(
                    'Leave nickname empty to use the login form. An empty channel joins none.',
                    'Leerer Nickname verwendet das Loginformular. Ein leerer Channel verbindet ohne Channel.', 'server.loginHelp')}</p>
                <label><span data-i18n="login.nickname">${this.text('Nickname', 'Nickname', 'login.nickname')}</span> <input type="text" data-login-nick></label>
                <label><span data-i18n="server.startChannels">${this.text('Start channels', 'Start-Channels', 'server.startChannels')}</span> <input type="text" data-login-channel maxlength="200"></label>
                <div data-login-sasl-section>
                    <label><input type="checkbox" data-login-sasl> <span data-i18n="server.useSasl">${this.text('Use SASL', 'SASL verwenden', 'server.useSasl')}</span></label>
                    <div class="multi-server-add-custom-fields" data-login-sasl-fields hidden>
                        <label><span data-i18n="login.sasl.mechanism">${this.text('Mechanism', 'Mechanismus', 'login.sasl.mechanism')}</span>
                            <select data-login-mechanism>
                                <option value="PLAIN">PLAIN</option>
                                <option value="SCRAM-SHA-256">SCRAM-SHA-256</option>
                                <option value="SCRAM-SHA-512">SCRAM-SHA-512</option>
                            </select>
                        </label>
                        <label><span data-i18n="login.sasl.username">${this.text('Account name', 'Kontoname', 'login.sasl.username')}</span> <input type="text" data-login-username maxlength="50" autocomplete="off"></label>
                        <label><span data-i18n="login.sasl.password">${this.text('Password', 'Passwort', 'login.sasl.password')}</span> <input type="password" data-login-password maxlength="200" autocomplete="new-password"></label>
                        <small data-i18n="server.passwordWarning">${this.text('Warning: the password is stored unencrypted in this browser and accessible to scripts on this site.',
                            'Achtung: Das Passwort wird unverschlüsselt im Browser gespeichert und ist für Skripte dieser Website lesbar.', 'server.passwordWarning')}</small>
                    </div>
                </div>
                <div class="multi-server-editor-actions">
                    <button type="button" class="multi-server-secondary" data-save-login data-i18n="server.saveLogin">${this.text('Save login', 'Anmeldung speichern', 'server.saveLogin')}</button>
                    <button type="button" class="multi-server-secondary" data-reset-login data-i18n="server.useLoginForm">${this.text('Use login form instead', 'Loginformular verwenden', 'server.useLoginForm')}</button>
                    <button type="button" class="multi-server-secondary" data-cancel-login data-i18n="embed.cancel">${this.text('Cancel', 'Abbrechen', 'embed.cancel')}</button>
                </div>
            </section>
            <div class="multi-server-add-captcha" data-add-server-captcha hidden>
                <small data-i18n="server.captchaHelp">${this.text('Complete the CAPTCHA before connecting.', 'Vor dem Verbinden das CAPTCHA ausfüllen.', 'server.captchaHelp')}</small>
            </div>
            <button type="button" class="multi-server-add-connect" data-panel-connect></button>`;
        if (this.customAvailable) {
            panel.querySelector('[data-personal-section]').innerHTML = `
                <fieldset class="multi-server-add-custom">
                    <legend data-i18n="server.personalServers">${this.text('Personal servers', 'Eigene Server', 'server.personalServers')}</legend>
                    <p class="multi-server-help" data-saved-capacity></p>
                    <div class="multi-server-add-choice-list" data-saved-list></div>
                    <button type="button" class="multi-server-secondary" data-new-server data-i18n="server.addServer">${this.text('Add server', 'Server hinzufügen', 'server.addServer')}</button>
                    <div class="multi-server-add-custom-fields" data-server-editor hidden>
                        <label><span data-i18n="server.name">${this.text('Name', 'Name', 'server.name')}</span> <input type="text" data-edit-name maxlength="80"></label>
                        <label><span data-i18n="server.hostname">${this.text('Hostname or IP', 'Hostname oder IP', 'server.hostname')}</span> <input type="text" data-edit-host maxlength="253"></label>
                        <label><span data-i18n="login.server.port">${this.text('Port', 'Port', 'login.server.port')}</span> <input type="number" data-edit-port min="1" max="65535" value="6697"></label>
                        <label><input type="checkbox" data-edit-tls checked> <span data-i18n="server.useTls">${this.text('Use TLS (recommended)', 'TLS verwenden (empfohlen)', 'server.useTls')}</span></label>
                        <small data-i18n="server.publicAddressHelp">${this.text('Only public addresses are allowed. Passwords are not stored here.',
                            'Nur öffentliche Adressen sind erlaubt. Passwörter werden hier nicht gespeichert.', 'server.publicAddressHelp')}</small>
                        <div class="multi-server-editor-actions">
                            <button type="button" class="multi-server-secondary" data-save-server data-i18n="server.saveWithoutConnecting">${this.text('Save without connecting', 'Ohne Verbindung speichern', 'server.saveWithoutConnecting')}</button>
                            <button type="button" class="multi-server-secondary" data-cancel-edit data-i18n="embed.cancel">${this.text('Cancel', 'Abbrechen', 'embed.cancel')}</button>
                        </div>
                    </div>
                </fieldset>`;
            panel.querySelector('[data-new-server]').addEventListener('click', () => this.editSavedServer(panel, null));
            panel.querySelector('[data-save-server]').addEventListener('click', () => this.saveEditedServer(panel));
            panel.querySelector('[data-cancel-edit]').addEventListener('click', () => {
                panel.querySelector('[data-server-editor]').hidden = true;
            });
        } else {
            panel.querySelector('[data-personal-section]').innerHTML = `
                <fieldset class="multi-server-add-custom">
                    <legend data-i18n="server.personalServers">${this.text('Personal servers', 'Eigene Server', 'server.personalServers')}</legend>
                    <p class="multi-server-help" data-i18n="server.personalDisabled">${this.text(
                        'Personal servers are disabled by the administrator.',
                        'Eigene Server sind vom Betreiber deaktiviert.', 'server.personalDisabled')}</p>
                </fieldset>`;
        }
        panel.querySelector('[data-login-sasl]').addEventListener('change', (event) => {
            panel.querySelector('[data-login-sasl-fields]').hidden = !event.target.checked;
        });
        panel.querySelector('[data-save-login]').addEventListener('click', () => this.saveEditedLogin(panel));
        panel.querySelector('[data-reset-login]').addEventListener('click', () => this.resetEditedLogin(panel));
        panel.querySelector('[data-cancel-login]').addEventListener('click', () => this.closeLoginEditor(panel));
        panel.querySelector('[data-panel-close]').addEventListener('click', () => this.closeAddServerPanel());
        panel.querySelector('[data-panel-connect]').addEventListener('click', () => {
            const activeKeys = new Set(Array.from(document.querySelectorAll('[data-connection-node]'))
                .map((node) => node.dataset.profileKey));
            if (!activeKeys.size) {
                this.closeAddServerPanel();
                return;
            }
            const servers = this.selectedServers().filter((server) => !activeKeys.has(this.profileKey(server)));
            if (servers.length) {
                this.startConnections(servers);
            }
        });
        return panel;
    }

    populateAddServerPanel(panel) {
        const activeNodes = Array.from(document.querySelectorAll('[data-connection-node]'));
        const activeKeys = new Set(activeNodes.map((node) => node.dataset.profileKey));
        const connectedList = panel.querySelector('[data-connected-server-list]');
        connectedList.replaceChildren();
        if (!activeNodes.length) {
            connectedList.textContent = this.text('No connected servers.', 'Keine Server verbunden.', 'server.noneConnected');
        }
        activeNodes.forEach((node) => {
            const row = document.createElement('div');
            row.className = 'multi-server-connected-row';
            const name = document.createElement('span');
            name.textContent = node.querySelector('.multi-server-node-button').textContent;
            const remove = document.createElement('button');
            remove.type = 'button';
            remove.textContent = this.text('Disconnect', 'Trennen', 'server.disconnect');
            remove.setAttribute('aria-label', `${remove.textContent}: ${name.textContent}`);
            remove.disabled = node.querySelector('.multi-server-disconnect').disabled;
            remove.addEventListener('click', () => this.removeConnection(node.dataset.connectionNode));
            row.append(name, remove);
            connectedList.appendChild(row);
        });
        const profiles = panel.querySelector('[data-profile-list]');
        profiles.replaceChildren();
        this.profileList.forEach((server) => {
            const choice = this.choices.find((item) => item.value === server.id);
            if (choice) {
                const row = this.appendServerChoice(profiles, server, choice.checked, activeKeys.has(server.id),
                    (checked) => { choice.checked = checked; });
                this.appendLoginAction(panel, row, server);
            }
        });
        if (this.customAvailable) {
            const list = panel.querySelector('[data-saved-list]');
            list.replaceChildren();
            if (!this.savedServers.length) {
                list.textContent = this.text('No personal servers saved.', 'Keine eigenen Server gespeichert.', 'server.noPersonalSaved');
            }
            this.savedServers.forEach((server) => {
                const connected = activeKeys.has(this.profileKey({ ...server, custom: true }));
                const row = this.appendServerChoice(list, server, this.selectedSavedIds.has(server.id), connected,
                    (checked) => {
                        if (checked) {
                            this.selectedSavedIds.add(server.id);
                            if (typeof window.clearRestoredChannelForCustomServer === 'function') {
                                window.clearRestoredChannelForCustomServer();
                            }
                        } else {
                            this.selectedSavedIds.delete(server.id);
                        }
                    });
                this.appendLoginAction(panel, row, { ...server, savedId: server.id });
                const actions = document.createElement('div');
                actions.className = 'multi-server-row-actions';
                ['edit', 'delete'].forEach((action) => {
                    const button = document.createElement('button');
                    button.type = 'button';
                    button.textContent = action === 'edit'
                        ? this.text('Edit', 'Bearbeiten', 'server.edit')
                        : this.text('Delete', 'Löschen', 'server.delete');
                    button.setAttribute('aria-label', `${button.textContent}: ${server.label}`);
                    button.disabled = connected || !this.storageAvailable;
                    if (connected) {
                        button.title = this.text('Disconnect before editing or deleting.', 'Zum Bearbeiten oder Löschen zuerst trennen.', 'server.disconnectBeforeEdit');
                    }
                    button.addEventListener('click', () => {
                        if (action === 'edit') this.editSavedServer(panel, server);
                        else this.deleteSavedServer(panel, server);
                    });
                    actions.appendChild(button);
                });
                row.appendChild(actions);
            });
            panel.querySelector('[data-saved-capacity]').textContent =
                this.text(`Saved in this browser: ${this.savedServers.length} / ${this.maxSavedServers}`,
                    `In diesem Browser gespeichert: ${this.savedServers.length} / ${this.maxSavedServers}`,
                    'server.savedCapacity', { count: this.savedServers.length, max: this.maxSavedServers });
            panel.querySelector('[data-new-server]').disabled =
                !this.storageAvailable || this.savedServers.length >= this.maxSavedServers;
            const addButton = panel.querySelector('[data-new-server]');
            addButton.title = !this.storageAvailable
                ? this.text('Browser storage is unavailable.', 'Der Browserspeicher ist nicht verfügbar.', 'server.storageUnavailable')
                : this.savedServers.length >= this.maxSavedServers
                    ? this.text('Delete a saved server to free a slot.', 'Lösche einen gespeicherten Server, um Platz zu schaffen.', 'server.freeSlot')
                    : '';
        }
        this.updateAddServerSelectionLimit();
    }

    appendServerChoice(list, server, selected, connected, setSelected) {
        const row = document.createElement('div');
        row.className = 'multi-server-profile-row';
        const label = document.createElement('label');
        label.className = 'multi-server-add-choice';
        const checkbox = document.createElement('input');
        checkbox.type = 'checkbox';
        checkbox.dataset.panelChoice = '';
        checkbox.dataset.connected = String(connected);
        checkbox.checked = selected && !connected;
        checkbox.addEventListener('change', () => {
            setSelected(checkbox.checked);
            this.saveServerSelection();
            this.updateLimit();
        });
        const name = document.createElement('span');
        name.textContent = server.label;
        const address = document.createElement('small');
        address.textContent = `${server.host}:${server.port} · ${server.tls ? 'TLS' : this.text('No TLS', 'Ohne TLS', 'server.noTls')}`
            + (connected ? ` · ${this.text('Connected', 'Verbunden', 'server.connected')}` : '');
        label.append(checkbox, name, address);
        row.appendChild(label);
        list.appendChild(row);
        return row;
    }

    appendLoginAction(panel, row, server) {
        const actions = document.createElement('div');
        actions.className = 'multi-server-row-actions';
        const button = document.createElement('button');
        button.type = 'button';
        button.textContent = this.text('Login settings', 'Anmeldung', 'server.loginSettings');
        button.setAttribute('aria-label', `${button.textContent}: ${server.label}`);
        button.disabled = !this.loginSettingsAvailable;
        button.addEventListener('click', () => this.editServerLogin(panel, server));
        actions.appendChild(button);
        row.appendChild(actions);
    }

    editServerLogin(panel, server) {
        const editor = panel.querySelector('[data-login-editor]');
        const key = this.loginSettingsKey(server);
        const settings = this.loginSettings[key];
        const serverEditor = panel.querySelector('[data-server-editor]');
        if (serverEditor) serverEditor.hidden = true;
        editor.dataset.loginKey = key;
        editor.dataset.serverLabel = server.label;
        editor.querySelector('[data-login-editor-title]').textContent =
            `${this.text('Login settings', 'Anmeldung', 'server.loginSettings')}: ${server.label}`;
        editor.querySelector('[data-login-nick]').value = settings ? settings.nick : '';
        editor.querySelector('[data-login-nick]').maxLength = document.getElementById('nickInput').maxLength;
        editor.querySelector('[data-login-channel]').value = settings ? settings.channel : '';
        editor.querySelector('[data-login-sasl]').checked = !!(settings && settings.useSasl);
        editor.querySelector('[data-login-mechanism]').value = settings ? settings.mechanism : 'PLAIN';
        editor.querySelector('[data-login-username]').value = settings ? settings.username : '';
        editor.querySelector('[data-login-password]').value = settings ? settings.password : '';
        editor.querySelector('[data-login-sasl-section]').hidden = !document.getElementById('useSaslAuth');
        editor.querySelector('[data-login-sasl-fields]').hidden = !editor.querySelector('[data-login-sasl]').checked;
        editor.hidden = false;
        editor.querySelector('[data-login-nick]').focus();
        editor.scrollIntoView({ block: 'nearest' });
    }

    saveEditedLogin(panel) {
        const editor = panel.querySelector('[data-login-editor]');
        const previous = this.loginSettings[editor.dataset.loginKey];
        const saslAvailable = !!document.getElementById('useSaslAuth');
        const settings = {
            nick: editor.querySelector('[data-login-nick]').value.trim(),
            channel: editor.querySelector('[data-login-channel]').value.trim(),
            useSasl: saslAvailable ? editor.querySelector('[data-login-sasl]').checked : !!(previous && previous.useSasl),
            mechanism: editor.querySelector('[data-login-mechanism]').value,
            username: editor.querySelector('[data-login-username]').value.trim(),
            password: editor.querySelector('[data-login-password]').value
        };
        const maxNickLength = document.getElementById('nickInput').maxLength;
        if ((settings.nick && (!/^[a-zA-Z0-9_\-\[\]{}\\|]+$/.test(settings.nick)
                || settings.nick.length > maxNickLength))
                || (settings.useSasl && (!settings.username || !settings.password))) {
            alert(this.text('Enter a valid nickname and, when SASL is enabled, an account name and password.',
                'Bitte einen gültigen Nickname und bei aktiviertem SASL Kontoname und Passwort eingeben.'));
            return;
        }
        if (!settings.useSasl) {
            settings.username = '';
            settings.password = '';
        }
        if (this.saveLoginSettings({ ...this.loginSettings, [editor.dataset.loginKey]: settings })) {
            this.closeLoginEditor(panel);
            this.updateLimit();
        }
    }

    resetEditedLogin(panel) {
        const editor = panel.querySelector('[data-login-editor]');
        const settings = { ...this.loginSettings };
        delete settings[editor.dataset.loginKey];
        if (this.saveLoginSettings(settings)) {
            this.closeLoginEditor(panel);
            this.updateLimit();
        }
    }

    closeLoginEditor(panel) {
        const editor = panel.querySelector('[data-login-editor]');
        editor.hidden = true;
        editor.querySelector('[data-login-password]').value = '';
    }

    updateAddServerSelectionLimit() {
        const panel = document.getElementById('multiServerAddPanel');
        if (!panel) return;
        const activeKeys = new Set(Array.from(document.querySelectorAll('[data-connection-node]'))
            .map((node) => node.dataset.profileKey));
        const selectedNew = this.selectedServers().filter((server) => !activeKeys.has(this.profileKey(server))).length;
        const total = activeKeys.size + selectedNew;
        panel.querySelector('[data-server-capacity]').textContent =
            this.text(`Connected: ${activeKeys.size} / ${this.maxConnections} · Selected: ${selectedNew}`,
                `Verbunden: ${activeKeys.size} / ${this.maxConnections} · Ausgewählt: ${selectedNew}`,
                'server.connectionCapacity', { count: activeKeys.size, max: this.maxConnections, selected: selectedNew });
        panel.querySelectorAll('[data-panel-choice]').forEach((choice) => {
            choice.disabled = choice.dataset.connected === 'true' || (!choice.checked && total >= this.maxConnections);
        });
        const button = panel.querySelector('[data-panel-connect]');
        button.textContent = activeKeys.size ? this.text('Connect selected', 'Auswahl verbinden', 'server.connectSelected')
            : this.text('Use selection', 'Auswahl übernehmen', 'server.useSelection');
        button.disabled = this.isConnecting || (activeKeys.size > 0 && selectedNew === 0);
        panel.querySelector('[data-add-server-captcha]').hidden = !window.captchaEnabled || !activeKeys.size;
    }

    editSavedServer(panel, server) {
        this.closeLoginEditor(panel);
        const editor = panel.querySelector('[data-server-editor]');
        editor.dataset.editId = server ? server.id : '';
        editor.querySelector('[data-edit-name]').value = server ? server.label : '';
        editor.querySelector('[data-edit-host]').value = server ? server.host : '';
        editor.querySelector('[data-edit-port]').value = server ? server.port : '6697';
        editor.querySelector('[data-edit-tls]').checked = server ? server.tls : true;
        editor.hidden = false;
        editor.querySelector('[data-edit-name]').focus();
    }

    saveEditedServer(panel) {
        const editor = panel.querySelector('[data-server-editor]');
        const id = editor.dataset.editId;
        if (!id && this.savedServers.length >= this.maxSavedServers) {
            alert(this.text('The saved-server limit has been reached.', 'Das Limit für gespeicherte Server ist erreicht.'));
            return;
        }
        const server = {
            id: id || this.createUuid(),
            label: editor.querySelector('[data-edit-name]').value.trim(),
            host: editor.querySelector('[data-edit-host]').value.trim().toLowerCase(),
            port: editor.querySelector('[data-edit-port]').value,
            tls: editor.querySelector('[data-edit-tls]').checked
        };
        if (!this.validServer(server)) {
            alert(this.text('Enter a name, a valid hostname or IP, and a port from 1 to 65535.',
                'Name, gültigen Hostnamen oder IP und Port von 1 bis 65535 eingeben.'));
            return;
        }
        server.port = String(Number(server.port));
        if (this.savedServers.some((item) => item.id !== id
                && this.profileKey({ ...item, custom: true }) === this.profileKey({ ...server, custom: true }))) {
            alert(this.text('This server is already saved.', 'Dieser Server ist bereits gespeichert.'));
            return;
        }
        const servers = id ? this.savedServers.map((item) => item.id === id ? server : item)
            : this.savedServers.concat(server);
        const previous = id && this.savedServers.find((item) => item.id === id);
        const destinationChanged = previous && this.loginSettingsKey({ ...previous, savedId: previous.id })
            !== this.loginSettingsKey({ ...server, savedId: server.id });
        if (destinationChanged && this.loginSettings[this.loginSettingsKey({ ...previous, savedId: previous.id })]
                && !confirm(this.text('Changing the address, port or TLS will remove this server’s saved login. Continue?',
                    'Eine Änderung von Adresse, Port oder TLS löscht die gespeicherte Anmeldung dieses Servers. Fortfahren?'))) {
            return;
        }
        if (this.saveServers(servers)) {
            if (destinationChanged) {
                this.removeStoredLogin(previous);
            }
            editor.hidden = true;
            this.populateAddServerPanel(panel);
            this.updateLimit();
        }
    }

    deleteSavedServer(panel, server) {
        if (!confirm(this.text(`Delete saved server "${server.label}"?`, `Gespeicherten Server "${server.label}" löschen?`))) {
            return;
        }
        if (this.saveServers(this.savedServers.filter((item) => item.id !== server.id))) {
            this.removeStoredLogin(server);
            this.selectedSavedIds.delete(server.id);
            this.saveServerSelection();
            panel.querySelector('[data-server-editor]').hidden = true;
            this.closeLoginEditor(panel);
            this.populateAddServerPanel(panel);
            this.updateLimit();
        }
    }

    removeStoredLogin(server) {
        const key = this.loginSettingsKey({ ...server, savedId: server.id });
        if (Object.prototype.hasOwnProperty.call(this.loginSettings, key)) {
            const settings = { ...this.loginSettings };
            delete settings[key];
            if (!this.saveLoginSettings(settings)) {
                alert(this.text('The old server login remains in browser storage; remove it from browser data.',
                    'Die alte Server-Anmeldung liegt noch im Browserspeicher; bitte die Browserdaten löschen.'));
            }
        }
    }

    moveCaptchaWidget(panel) {
        const captchaWidget = document.querySelector('.cf-turnstile, .g-recaptcha');
        const captchaContainer = panel.querySelector('[data-add-server-captcha]');
        if (captchaWidget && captchaContainer && !captchaContainer.contains(captchaWidget)) {
            this.captchaWidgetOrigin = {
                parent: captchaWidget.parentElement,
                nextSibling: captchaWidget.nextSibling
            };
            captchaContainer.insertBefore(captchaWidget, captchaContainer.firstChild);
        }
    }

    restoreCaptchaWidget() {
        if (!this.captchaWidgetOrigin) {
            return;
        }
        const captchaWidget = document.querySelector('.cf-turnstile, .g-recaptcha');
        const { parent, nextSibling } = this.captchaWidgetOrigin;
        if (captchaWidget && parent) {
            parent.insertBefore(captchaWidget, nextSibling && nextSibling.parentElement === parent ? nextSibling : null);
        }
        this.captchaWidgetOrigin = null;
    }

    closeAddServerPanel() {
        const panel = document.getElementById('multiServerAddPanel');
        if (panel) {
            panel.hidden = true;
            const editor = panel.querySelector('[data-server-editor]');
            if (editor) editor.hidden = true;
            this.closeLoginEditor(panel);
        }
        document.querySelectorAll('[data-login-manage-servers], [data-multi-add-server]')
            .forEach((button) => button.setAttribute('aria-expanded', 'false'));
        this.restoreCaptchaWidget();
    }

    showAbout() {
        const shell = this.ensureShell();
        const frames = shell.querySelector('.multi-server-frames');
        let aboutFrame = document.getElementById('multiServerAboutFrame');
        const activeFrame = shell.querySelector('.multi-server-frame.active');
        if (activeFrame) {
            this.lastActiveConnectionId = activeFrame.id.replace(/^frame-/, '');
        }
        this.closeAddServerPanel();
        if (!aboutFrame) {
            aboutFrame = document.createElement('iframe');
            aboutFrame.id = 'multiServerAboutFrame';
            aboutFrame.className = 'multi-server-about-frame';
            aboutFrame.title = 'About jWebIRC';
            aboutFrame.addEventListener('load', () => {
                const backLink = aboutFrame.contentDocument.querySelector('.back-link');
                if (backLink) {
                    backLink.addEventListener('click', (event) => {
                        event.preventDefault();
                        this.returnFromAbout();
                    });
                }
            });
            frames.appendChild(aboutFrame);
            aboutFrame.src = 'about.jsp';
        }
        shell.querySelectorAll('.multi-server-frame').forEach((frame) => frame.classList.remove('active'));
        aboutFrame.classList.add('active');
        shell.querySelectorAll('[data-connection-node] .multi-server-node-button')
            .forEach((button) => button.setAttribute('aria-current', 'false'));
        const loginButton = shell.querySelector('[data-multi-login]');
        if (loginButton) {
            loginButton.setAttribute('aria-current', 'false');
        }
        const aboutButton = shell.querySelector('[data-multi-about]');
        if (aboutButton) {
            aboutButton.setAttribute('aria-current', 'page');
        }
        document.body.classList.add('multi-server-active');
    }

    returnFromAbout() {
        const aboutFrame = document.getElementById('multiServerAboutFrame');
        if (aboutFrame) {
            aboutFrame.classList.remove('active');
        }
        const aboutButton = document.querySelector('[data-multi-about]');
        if (aboutButton) {
            aboutButton.setAttribute('aria-current', 'false');
        }
        if (this.lastActiveConnectionId && document.getElementById(`frame-${this.lastActiveConnectionId}`)) {
            this.activate(this.lastActiveConnectionId);
        } else {
            const firstConnection = document.querySelector('[data-connection-node]');
            if (firstConnection) {
                this.activate(firstConnection.dataset.connectionNode);
            } else {
                document.body.classList.remove('multi-server-active');
                const loginButton = document.querySelector('[data-multi-login]');
                if (loginButton) {
                    loginButton.setAttribute('aria-current', 'page');
                }
            }
        }
    }

    resetCaptchaForAdditionalLogin() {
        if (!window.captchaEnabled) {
            return;
        }
        const tokenField = document.getElementById('captchaToken');
        if (tokenField) {
            tokenField.value = '';
        }
        document.querySelectorAll('textarea[name="g-recaptcha-response"], input[name="cf-turnstile-response"]')
            .forEach((field) => { field.value = ''; });

        if (window.captchaType === 'TURNSTILE' && window.turnstile && typeof window.turnstile.reset === 'function') {
            window.turnstile.reset();
        } else if (window.captchaType === 'RECAPTCHA_V2' && window.grecaptcha
                && typeof window.grecaptcha.reset === 'function') {
            window.grecaptcha.reset();
        }
    }

    activate(connectionId) {
        const shell = document.getElementById('multiServerShell');
        if (!shell) {
            return;
        }
        const aboutFrame = document.getElementById('multiServerAboutFrame');
        if (aboutFrame) {
            aboutFrame.classList.remove('active');
        }
        shell.querySelectorAll('.multi-server-frame').forEach((frame) => {
            frame.classList.toggle('active', frame.id === `frame-${connectionId}`);
        });
        shell.querySelectorAll('[data-connection-node] .multi-server-node-button').forEach((button) => {
            button.setAttribute('aria-current', button.parentElement.dataset.connectionNode === connectionId ? 'page' : 'false');
        });
        const loginButton = shell.querySelector('[data-multi-login]');
        if (loginButton) {
            loginButton.setAttribute('aria-current', 'false');
        }
        const addServerButton = shell.querySelector('[data-multi-add-server]');
        if (addServerButton) {
            addServerButton.setAttribute('aria-current', 'false');
        }
        const aboutButton = shell.querySelector('[data-multi-about]');
        if (aboutButton) {
            aboutButton.setAttribute('aria-current', 'false');
        }
        this.lastActiveConnectionId = connectionId;
        const activeNode = Array.from(shell.querySelectorAll('[data-connection-node]'))
            .find((node) => node.dataset.connectionNode === connectionId);
        if (activeNode) {
            this.rememberedActiveServer = activeNode.dataset.selectionKey;
            this.saveServerSelection(false);
        }
        document.body.classList.add('multi-server-active');

        const frame = document.getElementById(`frame-${connectionId}`);
        if (frame) {
            try {
                const frameWindow = frame.contentWindow;
                if (frameWindow.location.origin === window.location.origin && frameWindow.chatManager) {
                    frameWindow.chatManager.restoreChatView();
                }
            } catch (error) {
                if (error.name !== 'SecurityError') throw error;
            }
        }
    }

    removeConnection(connectionId) {
        const shell = document.getElementById('multiServerShell');
        const node = shell.querySelector(`[data-connection-node="${connectionId}"]`);
        const frame = document.getElementById(`frame-${connectionId}`);
        const wasActive = frame && frame.classList.contains('active');
        const restoreFocus = node && node.contains(document.activeElement);
        if (frame) {
            frame.src = 'about:blank';
            frame.remove();
        }
        if (node) {
            const profileKey = node.dataset.profileKey;
            node.remove();
            const choice = this.choices.find((item) => item.value === profileKey);
            if (choice && this.customAvailable) {
                choice.checked = false;
            }
            this.savedServers.forEach((server) => {
                if (this.profileKey({ ...server, custom: true }) === profileKey) {
                    this.selectedSavedIds.delete(server.id);
                }
            });
        }
        const next = shell.querySelector('[data-connection-node]');
        if (wasActive && next) {
            this.activate(next.dataset.connectionNode);
        } else if (!next && !document.querySelector('.multi-server-about-frame.active')) {
            document.body.classList.remove('multi-server-active');
            this.closeAddServerPanel();
        }
        const panel = document.getElementById('multiServerAddPanel');
        if (panel && !panel.hidden) {
            this.populateAddServerPanel(panel);
        }
        this.updateLimit();
        if (restoreFocus) {
            const focusTarget = next ? next.querySelector('.multi-server-node-button')
                : document.body.classList.contains('multi-server-active')
                    ? document.querySelector('[data-multi-add-server]') || document.querySelector('[data-multi-about]')
                    : document.querySelector('[data-login-manage-servers]') || document.getElementById('nickInput');
            if (focusTarget) focusTarget.focus();
        }
    }

    createUuid() {
        if (window.crypto && typeof window.crypto.randomUUID === 'function') {
            return window.crypto.randomUUID();
        }
        return 'xxxxxxxx-xxxx-4xxx-yxxx-xxxxxxxxxxxx'.replace(/[xy]/g, (character) => {
            const random = Math.random() * 16 | 0;
            return (character === 'x' ? random : (random & 3 | 8)).toString(16);
        });
    }
}

function initializeMultiServerController() {
    const form = document.getElementById('loginForm');
    if (!form || !form.querySelector('[data-server-choice]')) {
        return;
    }
    new MultiServerController(form).initialize();
}

if (document.readyState === 'loading') {
    document.addEventListener('DOMContentLoaded', initializeMultiServerController);
} else {
    initializeMultiServerController();
}
