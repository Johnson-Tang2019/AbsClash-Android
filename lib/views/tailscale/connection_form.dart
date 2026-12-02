import 'package:fl_clash/common/context.dart';
import 'package:fl_clash/features/form/form_page.dart';
import 'package:fl_clash/features/form/form_row.dart';
import 'package:fl_clash/ui/ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

typedef TailscaleConnectionDetails = ({
  String name,
  String hostname,
  String controlUrl,
});

class TailscaleConnectionForm extends StatefulWidget {
  final String initialName;
  final Set<String> existingNames;

  const TailscaleConnectionForm({
    super.key,
    required this.initialName,
    required this.existingNames,
  });

  @override
  State<TailscaleConnectionForm> createState() =>
      _TailscaleConnectionFormState();
}

class _TailscaleConnectionFormState extends State<TailscaleConnectionForm> {
  late final TextEditingController _nameController;
  late final TextEditingController _hostnameController;
  late final TextEditingController _serverController;
  String? _error;

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController(text: widget.initialName);
    _hostnameController = TextEditingController(text: 'absclash');
    _serverController = TextEditingController(
      text: 'https://controlplane.tailscale.com',
    );
  }

  @override
  void dispose() {
    _nameController.dispose();
    _hostnameController.dispose();
    _serverController.dispose();
    super.dispose();
  }

  void _submit() {
    final l10n = context.appLocalizations;
    final name = _nameController.text.trim();
    final hostname = _hostnameController.text.trim();
    final controlUrl = _serverController.text.trim();
    final uri = Uri.tryParse(controlUrl);
    final error = name.isEmpty
        ? l10n.emptyTip(l10n.name)
        : widget.existingNames.contains(name)
        ? l10n.existsTip(name)
        : hostname.isEmpty
        ? l10n.emptyTip(l10n.hostname)
        : uri == null ||
              uri.scheme != 'https' ||
              uri.host.isEmpty ||
              uri.userInfo.isNotEmpty ||
              uri.hasFragment ||
              uri.hasQuery
        ? l10n.tailscaleInvalidServer
        : null;
    if (error != null) {
      setState(() => _error = error);
      return;
    }
    Navigator.of(context).pop<TailscaleConnectionDetails>((
      name: name,
      hostname: hostname,
      controlUrl: controlUrl,
    ));
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.appLocalizations;
    return FormPage(
      title: l10n.tailscaleConnectionSettings,
      saveLabel: l10n.tailscaleSaveAndLogin,
      onSave: _submit,
      error: _error,
      children: [
        generateSection(
          items: [
            FormRow(
              title: l10n.name,
              trailing: FormRowTextField(
                controller: _nameController,
                textInputAction: TextInputAction.next,
                autocorrect: false,
              ),
            ),
            FormRow(
              title: l10n.hostname,
              trailing: FormRowTextField(
                controller: _hostnameController,
                textInputAction: TextInputAction.next,
                autocorrect: false,
              ),
            ),
            FormRow(
              title: l10n.tailscaleControlServer,
              trailing: FormRowTextField(
                controller: _serverController,
                keyboardType: TextInputType.url,
                textInputAction: TextInputAction.done,
                autocorrect: false,
                onFieldSubmitted: (_) => _submit(),
              ),
            ),
          ],
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Text(
            l10n.tailscaleControlServerHint,
            style: AppTextStyle.footnote
                .of(context)
                .copyWith(color: context.colorScheme.onSurfaceVariant),
          ),
        ),
      ],
    );
  }
}
