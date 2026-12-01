import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../constants/app_colors.dart';
import '../providers/app_provider.dart';
import 'tool_catalog.dart';

class ToolsPage extends StatefulWidget {
  const ToolsPage({
    super.key,
    this.active = true,
    this.openLastRequest = 0,
    this.openLastOnEntry = false,
  });
  final bool active;
  final int openLastRequest;
  final bool openLastOnEntry;

  @override
  State<ToolsPage> createState() => _ToolsPageState();
}

class _ToolsPageState extends State<ToolsPage> {
  AppTool? _selectedTool;

  void _restoreTool() {
    final provider = context.read<AppProvider>();
    _selectedTool = widget.openLastOnEntry || provider.autoOpenLastTool
        ? AppTool.fromId(provider.lastTool)
        : null;
  }

  @override
  void initState() {
    super.initState();
    _restoreTool();
  }

  @override
  void didUpdateWidget(covariant ToolsPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.openLastRequest != oldWidget.openLastRequest) {
      final last = context.read<AppProvider>().lastTool;
      _selectedTool = AppTool.fromId(last);
    } else if (widget.active && !oldWidget.active) {
      _restoreTool();
    }
  }

  void _openTool(AppTool tool) {
    context.read<AppProvider>().setLastTool(tool.id);
    setState(() => _selectedTool = tool);
  }

  void _backToTools() => setState(() => _selectedTool = null);

  @override
  Widget build(BuildContext context) {
    final selectedTool = _selectedTool;
    if (widget.active && selectedTool != null) {
      return PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, result) {
          if (!didPop) setState(() => _selectedTool = null);
        },
        child: selectedTool.buildPage(onBack: _backToTools),
      );
    }
    return Scaffold(
      appBar: AppBar(title: const Text('工具')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
            children: [
              Container(
                clipBehavior: Clip.antiAlias,
                decoration: BoxDecoration(
                  color: AppColors.surface,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: const Color(0xFFE7E8EB)),
                ),
                child: GridView.builder(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  padding: const EdgeInsets.all(8),
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 4,
                    mainAxisExtent: 104,
                    crossAxisSpacing: 8,
                    mainAxisSpacing: 12,
                  ),
                  itemCount: AppTool.sorted.length,
                  itemBuilder: (context, index) {
                    final tool = AppTool.sorted[index];
                    return InkWell(
                      borderRadius: BorderRadius.circular(16),
                      onTap: () => _openTool(tool),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Container(
                            width: 52,
                            height: 52,
                            decoration: BoxDecoration(
                              color: AppColors.surface,
                              borderRadius: BorderRadius.circular(16),
                              border: Border.all(
                                color: const Color(0xFFE8E8E8),
                              ),
                            ),
                            child: tool.icon,
                          ),
                          const SizedBox(height: 8),
                          Text(
                            tool.label,
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w400,
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
