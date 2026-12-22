// SPDX-License-Identifier: GPL-3.0-or-later

import 'package:material_ui/material_ui.dart';

import '../../core/models/stop.dart';
import '../../l10n/generated/app_localizations.dart';

/// The plans A to D of a stop or of a leg, in their sheet (F1.6): the
/// [title], the [plans] by letter, and the button that adds one while there
/// are fewer than 4.
class PlansList extends StatelessWidget {
  /// Creates the list.
  const PlansList({
    required this.title,
    required this.plans,
    required this.onAdd,
    this.subtitle,
    super.key,
  });

  /// Whose plans they are.
  final String title;

  /// More about [title], if it does not say it all.
  final String? subtitle;

  /// Every plan, by letter.
  final List<PlanTile> plans;

  /// Adds an alternative.
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) => SafeArea(
    child: ListView(
      shrinkWrap: true,
      padding: const EdgeInsets.symmetric(vertical: 8),
      children: [
        ListTile(
          title: Semantics(
            header: true,
            child: Text(title, style: Theme.of(context).textTheme.titleMedium),
          ),
          subtitle: subtitle == null ? null : Text(subtitle!),
        ),
        ...plans,
        if (plans.length < Plan.values.length)
          ListTile(
            key: const Key('addPlan'),
            leading: const Icon(Icons.add_rounded),
            title: Text(AppLocalizations.of(context).planAdd),
            onTap: onAdd,
          ),
      ],
    ),
  );
}

/// A plan in a [PlansList]. A tap puts it in use (flow FL2); one that is not
/// in use can be removed.
class PlanTile extends StatelessWidget {
  /// Creates the row of [plan].
  const PlanTile({
    required this.plan,
    required this.inUse,
    required this.name,
    required this.details,
    required this.onUse,
    required this.onRemove,
    this.spokenDetails,
    super.key,
  });

  /// Its letter.
  final Plan plan;

  /// True for the plan the day shows.
  final bool inUse;

  /// What the plan is: a stop, or a means of transport.
  final String name;

  /// What tells it from the others, such as how long it takes.
  final String details;

  /// [details] for screen readers, when they would read a sign wrong.
  final String? spokenDetails;

  /// Puts it in use.
  final VoidCallback onUse;

  /// Removes it.
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    String facts(String details) => [
      l10n.planLabel(plan.letter),
      if (inUse) l10n.planInUse,
      details,
    ].join(' · ');
    return ListTile(
      key: Key('plan-${plan.name}'),
      selected: inUse,
      // The plan in use has the soft accent (docs/DESIGN.md).
      selectedTileColor: Theme.of(context).colorScheme.primaryContainer,
      leading: CircleAvatar(radius: 16, child: Text(plan.letter)),
      title: Text(name),
      subtitle: Text(
        facts(details),
        semanticsLabel: spokenDetails == null ? null : facts(spokenDetails!),
      ),
      trailing: inUse
          ? const Icon(Icons.check_rounded)
          : IconButton(
              key: Key('removePlan-${plan.name}'),
              tooltip: l10n.planRemove,
              onPressed: onRemove,
              icon: const Icon(Icons.delete_outline_rounded),
            ),
      onTap: inUse ? null : onUse,
    );
  }
}

/// Says that [plan] was removed, with "Restore" (PRD 9.5): [restore] returns
/// false when there are 4 plans again, and the message says why.
void showPlanRemoved(
  ScaffoldMessengerState messenger,
  AppLocalizations l10n,
  Plan plan, {
  required Future<bool> Function() restore,
}) => messenger
  ..hideCurrentSnackBar()
  ..showSnackBar(
    SnackBar(
      content: Text(l10n.planRemoved(plan.letter)),
      action: SnackBarAction(
        label: l10n.actionRestore,
        onPressed: () async {
          if (await restore()) return;
          messenger.showSnackBar(SnackBar(content: Text(l10n.planRestoreFull)));
        },
      ),
    ),
  );
