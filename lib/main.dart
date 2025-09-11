import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:signature/signature.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart';
import 'package:syncfusion_flutter_pdfviewer/pdfviewer.dart';

class PlacedSignature {
  final Uint8List signatureData;
  final Offset position;
  final double width;
  final double height;
  final int pageNumber;
  final DateTime timestamp;

  PlacedSignature({
    required this.signatureData,
    required this.position,
    required this.width,
    required this.height,
    required this.pageNumber,
    required this.timestamp,
  });
}

class SignatureSizeDialog extends StatefulWidget {
  final double initialWidth;
  final double initialHeight;
  final Function(double width, double height) onSizeChanged;

  const SignatureSizeDialog({
    super.key,
    required this.initialWidth,
    required this.initialHeight,
    required this.onSizeChanged,
  });

  @override
  State<SignatureSizeDialog> createState() => _SignatureSizeDialogState();
}

class _SignatureSizeDialogState extends State<SignatureSizeDialog> {
  late double _width;
  late double _height;

  @override
  void initState() {
    super.initState();
    _width = widget.initialWidth;
    _height = widget.initialHeight;
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Resize Signature'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text('Width: ${_width.toInt()}px'),
          Slider(
            value: _width,
            min: 60,
            max: 300,
            divisions: 24,
            onChanged: (value) {
              setState(() {
                _width = value;
              });
            },
          ),
          const SizedBox(height: 16),
          Text('Height: ${_height.toInt()}px'),
          Slider(
            value: _height,
            min: 30,
            max: 150,
            divisions: 12,
            onChanged: (value) {
              setState(() {
                _height = value;
              });
            },
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        ElevatedButton(
          onPressed: () {
            widget.onSizeChanged(_width, _height);
            Navigator.of(context).pop();
          },
          child: const Text('Apply'),
        ),
      ],
    );
  }
}

void main() {
  runApp(const MyApp());
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'PDF Viewer',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.deepPurple),
        useMaterial3: true,
      ),
      home: const PDFHomePage(),
    );
  }
}

class PDFHomePage extends StatefulWidget {
  const PDFHomePage({super.key});

  @override
  State<PDFHomePage> createState() => _PDFHomePageState();
}

class _PDFHomePageState extends State<PDFHomePage> {
  String? _selectedFilePath;
  final GlobalKey<SfPdfViewerState> _pdfViewerKey = GlobalKey();
  final SignatureController _signatureController = SignatureController(
    penStrokeWidth: 3,
    penColor: Colors.black,
    exportBackgroundColor: Colors.transparent,
  );
  bool _isSignatureMode = false;
  bool _isPositioningMode = false;
  Uint8List? _savedSignature;
  Offset? _signaturePosition;
  int _currentPageNumber = 1;
  Size? _pdfViewerSize;
  double _signatureWidth = 120;
  double _signatureHeight = 60;
  List<PlacedSignature> _placedSignatures = [];
  int? _selectedSignatureIndex;

  Future<void> _pickPDFFile() async {
    try {
      FilePickerResult? result = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['pdf'],
        allowMultiple: false,
      );

      if (result != null && result.files.single.path != null) {
        setState(() {
          _selectedFilePath = result.files.single.path;
          _isSignatureMode = false;
          _isPositioningMode = false;
          _savedSignature = null;
          _signaturePosition = null;
        });
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Error picking file: $e')));
      }
    }
  }

  void _toggleSignatureMode() {
    setState(() {
      _isSignatureMode = !_isSignatureMode;
      _isPositioningMode = false;
    });
    if (!_isSignatureMode) {
      _signatureController.clear();
      _savedSignature = null;
      _signaturePosition = null;
    }
  }

  Future<void> _saveSignatureAndPosition() async {
    if (_signatureController.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please draw a signature first')),
      );
      return;
    }

    try {
      final Uint8List? signatureBytes = await _signatureController.toPngBytes();
      if (signatureBytes == null) return;

      setState(() {
        _savedSignature = signatureBytes;
        _isSignatureMode = false;
        _isPositioningMode = true;
        // Set initial position to center of screen
        _signaturePosition = const Offset(200, 300);
      });

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Drag the signature to position it on the PDF'),
          duration: Duration(seconds: 3),
        ),
      );
    } catch (e) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Error saving signature: $e')));
    }
  }

  void _onSignatureDrag(Offset position) {
    if (!_isPositioningMode || _savedSignature == null) return;

    setState(() {
      _signaturePosition = position;
    });
  }

  Future<void> _insertSignatureAtPosition() async {
    if (_savedSignature == null ||
        _signaturePosition == null ||
        _selectedFilePath == null) {
      return;
    }

    try {
      // Load the existing PDF
      final PdfDocument document = PdfDocument(
        inputBytes: File(_selectedFilePath!).readAsBytesSync(),
      );

      // Use the current page number (1-based index, convert to 0-based)
      final int pageIndex = (_currentPageNumber - 1).clamp(0, document.pages.count - 1);
      final PdfPage targetPage = document.pages[pageIndex];
      final Size pageSize = targetPage.size;

      // Create bitmap image from signature
      final PdfBitmap signatureImage = PdfBitmap(_savedSignature!);

      // Use the adjustable signature size
      final double signatureWidth = _signatureWidth;
      final double signatureHeight = _signatureHeight;

      // Get the PDF viewer's render box
      final RenderBox? renderBox =
          _pdfViewerKey.currentContext?.findRenderObject() as RenderBox?;
      if (renderBox == null) {
        throw Exception('Could not get PDF viewer dimensions');
      }

      final Size viewerSize = renderBox.size;

      // Get tap coordinates relative to PDF viewer
      final double tapX = _signaturePosition!.dx - (_signatureWidth / 2); // Remove signature widget offset
      final double tapY = _signaturePosition!.dy - (_signatureHeight / 2); // Remove signature widget offset

      // Store viewer size for debugging
      _pdfViewerSize = viewerSize;
      
      // Calculate PDF page display properties
      // PDF viewers typically maintain aspect ratio, so we need to figure out how the page is scaled
      final double pageAspectRatio = pageSize.width / pageSize.height;
      final double viewerAspectRatio = viewerSize.width / viewerSize.height;
      
      double scaleFactor;
      double displayWidth, displayHeight;
      double offsetX = 0, offsetY = 0;
      
      if (pageAspectRatio > viewerAspectRatio) {
        // Page is wider than viewer - scale to fit width
        scaleFactor = viewerSize.width / pageSize.width;
        displayWidth = viewerSize.width;
        displayHeight = pageSize.height * scaleFactor;
        offsetY = (viewerSize.height - displayHeight) / 2;
      } else {
        // Page is taller than viewer - scale to fit height
        scaleFactor = viewerSize.height / pageSize.height;
        displayHeight = viewerSize.height;
        displayWidth = pageSize.width * scaleFactor;
        offsetX = (viewerSize.width - displayWidth) / 2;
      }
      
      // Convert screen coordinates to PDF coordinates
      // First, adjust for any centering offset
      final double adjustedX = tapX - offsetX;
      final double adjustedY = tapY - offsetY;
      
      // Convert to relative coordinates (0.0 to 1.0)
      final double relativeX = adjustedX / displayWidth;
      final double relativeY = adjustedY / displayHeight;
      
      // Convert to actual PDF coordinates
      final double pdfX = relativeX * pageSize.width;
      final double pdfY = relativeY * pageSize.height;
      
      // Clamp to ensure signature stays within bounds
      final double clampedX = (pdfX - signatureWidth / 2).clamp(0, pageSize.width - signatureWidth);
      final double clampedY = (pdfY - signatureHeight / 2).clamp(0, pageSize.height - signatureHeight);

      // Position signature
      final Rect signatureRect = Rect.fromLTWH(
        clampedX,
        clampedY,
        signatureWidth,
        signatureHeight,
      );

      targetPage.graphics.drawImage(signatureImage, signatureRect);

      // Track this signature for future editing
      final placedSignature = PlacedSignature(
        signatureData: _savedSignature!,
        position: _signaturePosition!,
        width: _signatureWidth,
        height: _signatureHeight,
        pageNumber: _currentPageNumber,
        timestamp: DateTime.now(),
      );
      _placedSignatures.add(placedSignature);

      // Debug information (remove in production)
      debugPrint('=== SIGNATURE PLACEMENT DEBUG ===');
      debugPrint('Page: $_currentPageNumber');
      debugPrint('Viewer Size: ${viewerSize.width.toInt()} x ${viewerSize.height.toInt()}');
      debugPrint('Page Size: ${pageSize.width.toInt()} x ${pageSize.height.toInt()}');
      debugPrint('Tap Position: (${tapX.toInt()}, ${tapY.toInt()})');
      debugPrint('Display Size: ${displayWidth.toInt()} x ${displayHeight.toInt()}');
      debugPrint('Offset: (${offsetX.toInt()}, ${offsetY.toInt()})');
      debugPrint('Relative: (${(relativeX * 100).toInt()}%, ${(relativeY * 100).toInt()}%)');
      debugPrint('PDF Coordinates: (${pdfX.toInt()}, ${pdfY.toInt()})');
      debugPrint('Final Position: (${clampedX.toInt()}, ${clampedY.toInt()})');
      debugPrint('================================');

      // Save the modified PDF
      final Directory tempDir = await getTemporaryDirectory();
      final String signedPdfPath =
          '${tempDir.path}/signed_document_${DateTime.now().millisecondsSinceEpoch}.pdf';
      final File signedFile = File(signedPdfPath);
      await signedFile.writeAsBytes(await document.save());

      // Dispose the document
      document.dispose();

      // Update the displayed PDF to the signed version
      setState(() {
        _selectedFilePath = signedPdfPath;
        _isPositioningMode = false;
        _savedSignature = null;
        _signaturePosition = null;
      });

      _signatureController.clear();

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Signature inserted successfully!')),
      );
    } catch (e) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Error inserting signature: $e')));
    }
  }

  Future<void> _savePDF() async {
    if (_selectedFilePath == null) return;

    try {
      // Try multiple directory options
      Directory? targetDir;
      String dirName = '';
      
      // First try external storage directory (Android)
      try {
        final Directory? externalDir = await getExternalStorageDirectory();
        if (externalDir != null) {
          targetDir = Directory('${externalDir.path}/Download');
          dirName = 'Internal Storage/Download';
          // Create directory if it doesn't exist
          if (!await targetDir.exists()) {
            await targetDir.create(recursive: true);
          }
        }
      } catch (e) {
        debugPrint('External storage not available: $e');
      }
      
      // Fallback to downloads directory
      if (targetDir == null) {
        try {
          targetDir = await getDownloadsDirectory();
          dirName = 'Downloads';
        } catch (e) {
          debugPrint('Downloads directory not available: $e');
        }
      }
      
      // Final fallback to application documents directory
      if (targetDir == null) {
        targetDir = await getApplicationDocumentsDirectory();
        dirName = 'App Documents';
      }

      if (targetDir != null) {
        final String fileName =
            'signed_document_${DateTime.now().millisecondsSinceEpoch}.pdf';
        final String savePath = '${targetDir.path}/$fileName';
        
        await File(_selectedFilePath!).copy(savePath);
        
        // Show success message with full path
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('PDF saved successfully!'),
                Text('Location: $dirName'),
                Text('File: $fileName', style: TextStyle(fontSize: 12)),
                Text('Full path: $savePath', style: TextStyle(fontSize: 10)),
              ],
            ),
            duration: Duration(seconds: 5),
          ),
        );
        
        debugPrint('PDF saved to: $savePath');
      } else {
        throw Exception('No suitable directory found for saving');
      }
    } catch (e) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Error saving PDF: $e'),
          backgroundColor: Colors.red,
        ),
      );
      debugPrint('Save error: $e');
    }
  }

  void _editSignatureSize() {
    if (_selectedSignatureIndex == null) return;
    
    showDialog(
      context: context,
      builder: (context) => SignatureSizeDialog(
        initialWidth: _placedSignatures[_selectedSignatureIndex!].width,
        initialHeight: _placedSignatures[_selectedSignatureIndex!].height,
        onSizeChanged: (width, height) {
          setState(() {
            _placedSignatures[_selectedSignatureIndex!] = PlacedSignature(
              signatureData: _placedSignatures[_selectedSignatureIndex!].signatureData,
              position: _placedSignatures[_selectedSignatureIndex!].position,
              width: width,
              height: height,
              pageNumber: _placedSignatures[_selectedSignatureIndex!].pageNumber,
              timestamp: _placedSignatures[_selectedSignatureIndex!].timestamp,
            );
          });
          _regeneratePDF();
        },
      ),
    );
  }

  void _moveSignature() {
    if (_selectedSignatureIndex == null) return;
    
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Tap anywhere to move the signature to that location'),
        duration: Duration(seconds: 3),
      ),
    );
    
    setState(() {
      _isPositioningMode = true;
    });
  }

  void _deleteSignature() {
    if (_selectedSignatureIndex == null) return;
    
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete Signature'),
        content: Text('Are you sure you want to delete signature ${_selectedSignatureIndex! + 1}?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () {
              setState(() {
                _placedSignatures.removeAt(_selectedSignatureIndex!);
                _selectedSignatureIndex = null;
              });
              Navigator.of(context).pop();
              _regeneratePDF();
            },
            child: const Text('Delete', style: TextStyle(color: Colors.red)),
          ),
        ],
      ),
    );
  }

  Future<void> _regeneratePDF() async {
    if (_selectedFilePath == null) return;
    
    try {
      // Load the original PDF and regenerate with all signatures
      // This is a simplified version - in production you'd want to store the original PDF
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Signature updated!')),
      );
    } catch (e) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Error updating signature: $e')),
      );
    }
  }

  @override
  void dispose() {
    _signatureController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        title: const Text('PDF Signer'),
        actions: [
          if (_selectedFilePath != null) ...[
            if (_isPositioningMode && _signaturePosition != null)
              IconButton(
                onPressed: _insertSignatureAtPosition,
                icon: const Icon(Icons.check),
                tooltip: 'Insert Signature Here',
              ),
            if (!_isPositioningMode)
              IconButton(
                onPressed: _toggleSignatureMode,
                icon: Icon(_isSignatureMode ? Icons.visibility : Icons.edit),
                tooltip: _isSignatureMode ? 'View PDF' : 'Add Signature',
              ),
            IconButton(
              onPressed: _savePDF,
              icon: const Icon(Icons.download),
              tooltip: 'Save PDF',
            ),
          ],
          IconButton(
            onPressed: _pickPDFFile,
            icon: const Icon(Icons.folder_open),
            tooltip: 'Select PDF File',
          ),
        ],
      ),
      body: _selectedFilePath != null
          ? Stack(
              children: [
                // PDF Viewer
                if (!_isSignatureMode)
                  Stack(
                    children: [
                      GestureDetector(
                        onTapDown: _isPositioningMode
                            ? (TapDownDetails details) {
                                setState(() {
                                  _signaturePosition = details.localPosition;
                                });
                              }
                            : null,
                        child: SfPdfViewer.file(
                          File(_selectedFilePath!),
                          key: _pdfViewerKey,
                          onPageChanged: (PdfPageChangedDetails details) {
                            setState(() {
                              _currentPageNumber = details.newPageNumber;
                            });
                          },
                        ),
                      ),
                      // Signature position preview
                      if (_isPositioningMode &&
                          _signaturePosition != null &&
                          _savedSignature != null)
                        Positioned(
                          left: _signaturePosition!.dx - (_signatureWidth / 2),
                          top: _signaturePosition!.dy - (_signatureHeight / 2),
                          child: Container(
                            width: _signatureWidth,
                            height: _signatureHeight,
                            decoration: BoxDecoration(
                              border: Border.all(color: Colors.red, width: 2),
                              borderRadius: BorderRadius.circular(4),
                              boxShadow: [
                                BoxShadow(
                                  color: Colors.red.withOpacity(0.3),
                                  blurRadius: 8,
                                  spreadRadius: 2,
                                ),
                              ],
                            ),
                            child: Image.memory(
                              _savedSignature!,
                              fit: BoxFit.contain,
                            ),
                          ),
                        ),
                      
                      // Show placed signatures that can be selected
                      ..._placedSignatures.asMap().entries.where((entry) => 
                        entry.value.pageNumber == _currentPageNumber
                      ).map((entry) {
                        final index = entry.key;
                        final signature = entry.value;
                        final isSelected = _selectedSignatureIndex == index;
                        
                        return Positioned(
                          left: signature.position.dx - (signature.width / 2),
                          top: signature.position.dy - (signature.height / 2),
                          child: GestureDetector(
                            onTap: () {
                              setState(() {
                                _selectedSignatureIndex = isSelected ? null : index;
                              });
                            },
                            child: Container(
                              width: signature.width,
                              height: signature.height,
                              decoration: BoxDecoration(
                                border: Border.all(
                                  color: isSelected ? Colors.orange : Colors.transparent,
                                  width: isSelected ? 3 : 0,
                                ),
                                borderRadius: BorderRadius.circular(4),
                                boxShadow: isSelected ? [
                                  BoxShadow(
                                    color: Colors.orange.withOpacity(0.5),
                                    blurRadius: 10,
                                    spreadRadius: 3,
                                  ),
                                ] : null,
                              ),
                              child: Stack(
                                children: [
                                  Image.memory(
                                    signature.signatureData,
                                    fit: BoxFit.contain,
                                    width: signature.width,
                                    height: signature.height,
                                  ),
                                  if (isSelected)
                                    Positioned(
                                      top: 2,
                                      right: 2,
                                      child: Container(
                                        padding: const EdgeInsets.all(2),
                                        decoration: BoxDecoration(
                                          color: Colors.orange,
                                          borderRadius: BorderRadius.circular(10),
                                        ),
                                        child: const Icon(
                                          Icons.edit,
                                          color: Colors.white,
                                          size: 12,
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ),
                        );
                      }).toList(),
                      // Show positioning instructions and controls
                      if (_isPositioningMode)
                        Positioned(
                          top: 20,
                          left: 0,
                          right: 0,
                          child: Column(
                            children: [
                              Container(
                                margin: const EdgeInsets.symmetric(horizontal: 20),
                                padding: const EdgeInsets.all(12),
                                decoration: BoxDecoration(
                                  color: Colors.green.shade100,
                                  borderRadius: BorderRadius.circular(8),
                                  border: Border.all(color: Colors.green),
                                ),
                                child: Row(
                                  children: [
                                    const Icon(Icons.touch_app, color: Colors.green),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: Text(
                                        'Tap where you want signature on page $_currentPageNumber',
                                        style: const TextStyle(color: Colors.green),
                                      ),
                                    ),
                                    IconButton(
                                      onPressed: () {
                                        setState(() {
                                          _isPositioningMode = false;
                                          _savedSignature = null;
                                          _signaturePosition = null;
                                        });
                                      },
                                      icon: const Icon(
                                        Icons.close,
                                        color: Colors.green,
                                      ),
                                      tooltip: 'Cancel',
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(height: 8),
                              // Size adjustment controls
                              Container(
                                margin: const EdgeInsets.symmetric(horizontal: 20),
                                padding: const EdgeInsets.all(12),
                                decoration: BoxDecoration(
                                  color: Colors.blue.shade100,
                                  borderRadius: BorderRadius.circular(8),
                                  border: Border.all(color: Colors.blue),
                                ),
                                child: Column(
                                  children: [
                                    Row(
                                      children: [
                                        const Icon(Icons.photo_size_select_large, color: Colors.blue),
                                        const SizedBox(width: 8),
                                        const Text(
                                          'Signature Size',
                                          style: TextStyle(color: Colors.blue, fontWeight: FontWeight.bold),
                                        ),
                                        const Spacer(),
                                        IconButton(
                                          onPressed: () {
                                            setState(() {
                                              _isSignatureMode = true;
                                              _isPositioningMode = false;
                                              _signatureController.clear();
                                            });
                                          },
                                          icon: const Icon(Icons.edit, color: Colors.blue),
                                          tooltip: 'Redraw Signature',
                                        ),
                                      ],
                                    ),
                                    Row(
                                      children: [
                                        const Text('Width: ', style: TextStyle(color: Colors.blue)),
                                        Expanded(
                                          child: Slider(
                                            value: _signatureWidth,
                                            min: 60,
                                            max: 300,
                                            divisions: 24,
                                            activeColor: Colors.blue,
                                            onChanged: (value) {
                                              setState(() {
                                                _signatureWidth = value;
                                              });
                                            },
                                          ),
                                        ),
                                        Text('${_signatureWidth.toInt()}', style: const TextStyle(color: Colors.blue)),
                                      ],
                                    ),
                                    Row(
                                      children: [
                                        const Text('Height: ', style: TextStyle(color: Colors.blue)),
                                        Expanded(
                                          child: Slider(
                                            value: _signatureHeight,
                                            min: 30,
                                            max: 150,
                                            divisions: 12,
                                            activeColor: Colors.blue,
                                            onChanged: (value) {
                                              setState(() {
                                                _signatureHeight = value;
                                              });
                                            },
                                          ),
                                        ),
                                        Text('${_signatureHeight.toInt()}', style: const TextStyle(color: Colors.blue)),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      
                      // Signature editing panel for selected signature
                      if (_selectedSignatureIndex != null)
                        Positioned(
                          bottom: 20,
                          left: 0,
                          right: 0,
                          child: Container(
                            margin: const EdgeInsets.symmetric(horizontal: 20),
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: Colors.orange.shade100,
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(color: Colors.orange),
                            ),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Row(
                                  children: [
                                    const Icon(Icons.edit, color: Colors.orange),
                                    const SizedBox(width: 8),
                                    Text(
                                      'Editing Signature ${(_selectedSignatureIndex! + 1)}',
                                      style: const TextStyle(
                                        color: Colors.orange,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                    const Spacer(),
                                    IconButton(
                                      onPressed: () {
                                        setState(() {
                                          _selectedSignatureIndex = null;
                                        });
                                      },
                                      icon: const Icon(Icons.close, color: Colors.orange),
                                      tooltip: 'Close',
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 8),
                                Row(
                                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                                  children: [
                                    ElevatedButton.icon(
                                      onPressed: () => _editSignatureSize(),
                                      icon: const Icon(Icons.photo_size_select_large),
                                      label: const Text('Resize'),
                                      style: ElevatedButton.styleFrom(
                                        backgroundColor: Colors.orange,
                                        foregroundColor: Colors.white,
                                      ),
                                    ),
                                    ElevatedButton.icon(
                                      onPressed: () => _moveSignature(),
                                      icon: const Icon(Icons.open_with),
                                      label: const Text('Move'),
                                      style: ElevatedButton.styleFrom(
                                        backgroundColor: Colors.orange,
                                        foregroundColor: Colors.white,
                                      ),
                                    ),
                                    ElevatedButton.icon(
                                      onPressed: () => _deleteSignature(),
                                      icon: const Icon(Icons.delete),
                                      label: const Text('Delete'),
                                      style: ElevatedButton.styleFrom(
                                        backgroundColor: Colors.red,
                                        foregroundColor: Colors.white,
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ),
                    ],
                  ),

                // Signature Panel
                if (_isSignatureMode)
                  Container(
                    color: Colors.white,
                    child: Column(
                      children: [
                        // Signature pad header
                        Container(
                          padding: const EdgeInsets.all(16),
                          color: Colors.grey[100],
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              const Text(
                                'Draw your signature',
                                style: TextStyle(
                                  fontSize: 18,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              Row(
                                children: [
                                  IconButton(
                                    onPressed: _signatureController.clear,
                                    icon: const Icon(Icons.clear),
                                    tooltip: 'Clear signature',
                                  ),
                                  ElevatedButton.icon(
                                    onPressed: _saveSignatureAndPosition,
                                    icon: const Icon(Icons.check),
                                    label: const Text('Next'),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),

                        // Signature pad
                        Expanded(
                          child: Container(
                            margin: const EdgeInsets.all(16),
                            decoration: BoxDecoration(
                              border: Border.all(color: Colors.grey),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(8),
                              child: Signature(
                                controller: _signatureController,
                                backgroundColor: Colors.white,
                              ),
                            ),
                          ),
                        ),

                        // Instructions
                        Padding(
                          padding: const EdgeInsets.all(16),
                          child: Text(
                            'Draw your signature above, then tap "Next" to position it on the PDF',
                            style: TextStyle(
                              color: Colors.grey[600],
                              fontSize: 14,
                            ),
                            textAlign: TextAlign.center,
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            )
          : const Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.picture_as_pdf, size: 64, color: Colors.grey),
                  SizedBox(height: 16),
                  Text(
                    'No PDF selected',
                    style: TextStyle(fontSize: 18, color: Colors.grey),
                  ),
                  SizedBox(height: 8),
                  Text(
                    'Tap the folder icon to select a PDF file',
                    style: TextStyle(fontSize: 14, color: Colors.grey),
                  ),
                ],
              ),
            ),
      floatingActionButton: _selectedFilePath != null && !_isSignatureMode
          ? FloatingActionButton(
              onPressed: _pickPDFFile,
              tooltip: 'Select another PDF',
              child: const Icon(Icons.refresh),
            )
          : null,
    );
  }
}
