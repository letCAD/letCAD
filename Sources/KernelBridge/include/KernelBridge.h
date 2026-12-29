// What letCAD needs of Open Cascade, as plain C, because Swift can't catch a C++ exception.
//
// - A `KBShape` is any piece of geometry: a solid, a face, an edge, a wire. Whoever gets one releases it with `kbRelease`.
// - Every function catches what Open Cascade throws, and answers NULL, false or a negative number when it can't do what it is
//   asked.
// - Faces, edges and vertices are numbered from 0, each distinct one once, in the order `kbSubShapes` gives them.
// - Nothing that is passed in is changed, except that meshing keeps the triangles on the shape, as Open Cascade does.
#ifndef KERNEL_BRIDGE_H
#define KERNEL_BRIDGE_H

#include <stdbool.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

#if defined(__clang__)
#pragma clang assume_nonnull begin
#endif

typedef struct KBShape KBShape;
typedef KBShape *_Nullable KBMade;  // NULL: it couldn't be made
typedef const KBShape *KBIn;

typedef struct { double x, y, z; } KBVector;
typedef struct { KBVector min, max; } KBBox;

// numbers the caller frees with `kbFree`; `count` is of points or of numbers, as each function says
typedef struct { double *_Nullable values; int32_t count; } KBNumbers;
typedef struct { KBMade *_Nullable shapes; int32_t count; } KBShapes;

void kbRelease(KBShape *shape);
void kbFree(void *_Nullable memory);

// MARK: - Making

KBMade kbBox(KBVector corner, double x, double y, double z);
KBMade kbCylinder(KBVector base, KBVector axis, double radius, double height);
KBMade kbCone(KBVector base, KBVector direction, double bottomRadius, double topRadius, double height);
KBMade kbSphere(KBVector centre, double radius);
KBMade kbVertex(KBVector point);
KBMade kbCompound(const KBIn _Nonnull *_Nullable shapes, int32_t count);
// the first shell in each: the outside, then the hollows
KBMade kbSolidFromShells(const KBIn _Nonnull *_Nullable shapes, int32_t count);
KBMade kbFace(KBIn wire, bool planar);
KBMade kbFaceWithHoles(KBIn outer, const KBIn _Nonnull *_Nullable holes, int32_t count);
KBMade kbExtrude(KBIn shape, KBVector by);
// all the way round when `angle` is 2π or `whole`
KBMade kbRevolve(KBIn shape, KBVector origin, KBVector direction, double angle, bool whole);

typedef enum { KBSweepFrenet, KBSweepCorrectedFrenet, KBSweepFixed, KBSweepAuxiliary } KBSweepMode;
KBMade kbSweep(KBIn spine, KBIn profile, KBSweepMode mode, KBVector binormal, const KBShape *_Nullable guide,
               int32_t transition, bool contact, bool correction, bool solid);
KBMade kbLoft(const KBIn _Nonnull *_Nullable wires, int32_t count, bool solid, bool ruled, double precision, bool compatible);

// MARK: - Wires

KBMade kbCircle(KBVector centre, KBVector normal, double radius);
KBMade kbLine(KBVector from, KBVector to);
KBMade kbArc(KBVector start, KBVector middle, KBVector end);
KBMade kbPolygon(const KBVector *_Nullable points, int32_t count, bool closed);
KBMade kbCubicSpline(const KBVector *_Nullable poles, int32_t count);
KBMade kbInterpolate(const KBVector *_Nullable points, int32_t count, bool closed, double tolerance);
KBMade kbJoinWires(const KBIn _Nonnull *_Nullable wires, int32_t count);
// the first wire in the shape
KBMade kbFirstWire(KBIn shape);
int32_t kbWireEdgeCount(KBIn wire);
// three numbers a point, following the wire
KBNumbers kbWireEdgePoints(KBIn wire, int32_t edge);
bool kbWireLength(KBIn wire, double *out);
// at 0 where the wire starts, to 1 where it ends
bool kbWireTangent(KBIn wire, double at, KBVector *out);

// MARK: - Changing

typedef enum { KBJoin, KBCut, KBCommon } KBBoolean;
// gives up after `seconds`, 0 for never
KBMade kbBoolean(KBIn a, KBIn b, KBBoolean operation, double fuzzy, int32_t glue, double seconds);
// `missed` when it removed nothing, or less than 0.001 mm³
KBMade kbCut(KBIn shape, KBIn tool, double seconds, bool *missed);

// one radius for each edge, or two when it changes along them
KBMade kbFillet(KBIn shape, const int32_t *_Nullable edges, const double *_Nullable starts, const double *_Nullable ends, int32_t count);
// radii at several places along each edge, from 0 to 1. `counts` says how many each edge has
KBMade kbFilletAlong(KBIn shape, const int32_t *_Nullable edges, const int32_t *_Nullable counts, int32_t count, const double *_Nullable places, const double *_Nullable radii);
// the edges a fillet would round, in its order: those that run smoothly into each other are one run, with the ones between
// that weren't asked for. Two numbers for each: which edge it is, and 1 when the fillet goes along it backwards
KBNumbers kbFilletEdges(KBIn shape, const int32_t *_Nullable edges, int32_t count);
KBMade kbChamfer(KBIn shape, const int32_t *_Nullable edges, const double *_Nullable distances, int32_t count);
// the corners of a flat face
KBMade kbFillet2D(KBIn face, const int32_t *_Nullable vertices, const double *_Nullable radii, int32_t count);
// `edges` has two for each distance
KBMade kbChamfer2D(KBIn face, const int32_t *_Nullable edges, const double *_Nullable distances, int32_t count);
KBMade kbDraft(KBIn shape, const int32_t *_Nullable faces, int32_t count, KBVector direction, double angle, KBVector point, KBVector normal);
KBMade kbShell(KBIn shape, const int32_t *_Nullable openFaces, int32_t count, double thickness);
KBMade kbOffset(KBIn shape, double distance, double tolerance, int32_t join, bool removeInternalEdges);
KBMade kbOffsetFace(KBIn face, double distance, int32_t join);
KBMade kbUnify(KBIn shape, bool edges, bool faces, bool splines);
KBMade kbCopy(KBIn shape, bool geometry, bool mesh);
// outside out, when the solid is inside out
KBMade kbForward(KBIn shape);

KBMade kbMove(KBIn shape, KBVector by);
KBMade kbRotate(KBIn shape, KBVector axis, double angle);
KBMade kbScale(KBIn shape, double factor);
KBMade kbMirror(KBIn shape, KBVector normal, KBVector origin);
// a turn, nine numbers row by row, then a move
KBMade kbPlace(KBIn shape, const double *matrix);

// MARK: - Asking

// in the order of TopAbs_ShapeEnum: compound 0, solid 2, shell 3, face 4, wire 5, edge 6, vertex 7
int32_t kbKind(KBIn shape);
int32_t kbCount(KBIn shape, int32_t kind);
// free `shapes` with `kbFree`, and release each
KBShapes kbSubShapes(KBIn shape, int32_t kind);
KBNumbers kbVertices(KBIn shape);
bool kbIsValid(KBIn shape);
// false when it encloses nothing
bool kbVolume(KBIn shape, double *out);
bool kbArea(KBIn shape, double *out);
bool kbBounds(KBIn shape, KBBox *out);
bool kbTightBounds(KBIn shape, bool withTolerance, KBBox *out);
typedef struct { double distance; KBVector a, b; int32_t solutions; } KBDistance;
bool kbDistance(KBIn a, KBIn b, double deflection, KBDistance *out);
// 0 inside, 1 outside, 2 on it, 3 unknown
int32_t kbClassify(KBIn solid, KBVector point, double tolerance);

// free both with `kbFree`: three numbers a point, three points a triangle
typedef struct { float *_Nullable points; int32_t pointCount; uint32_t *_Nullable corners; int32_t cornerCount; } KBMesh;
bool kbMesh(KBIn shape, double linear, double angular, KBMesh *out);

// MARK: - Faces

bool kbFaceIsPlanar(KBIn face);
// in its middle, out of the solid
bool kbFaceNormal(KBIn face, KBVector *out);
double kbFaceArea(KBIn face, double tolerance);
int32_t kbFaceClassify(KBIn face, KBVector point, double tolerance);
typedef struct { KBVector point; double u, v, distance; } KBProjection;
bool kbFaceProject(KBIn face, KBVector point, KBProjection *out);

// MARK: - Edges

// in the order of GeomAbs_CurveType: line 0, circle 1, … other 8
int32_t kbEdgeCurve(KBIn edge);
double kbEdgeLength(KBIn edge);
bool kbEdgeRange(KBIn edge, double *first, double *last);
bool kbEdgePoint(KBIn edge, double at, KBVector *out);
bool kbEdgeTangent(KBIn edge, double at, KBVector *out);
KBNumbers kbEdgePoints(KBIn edge, int32_t count);
// the same distance apart, measured along the edge
KBNumbers kbEdgeEvenPoints(KBIn edge, int32_t count);
// negative when the edge has no curve
double kbEdgeDistance(KBIn edge, KBVector point);
bool kbEdgeIsSeam(KBIn edge, KBIn face);
// the numbers of the faces it is an edge of
KBNumbers kbEdgeFaces(KBIn edge, KBIn shape);

// MARK: - Files

KBMade kbReadBREP(const char *path);
KBMade kbReadSTEP(const char *path);
KBMade kbReadIGES(const char *path);
KBMade kbReadSTL(const char *path);
bool kbWriteBREP(KBIn shape, const char *path, bool triangles, bool normals);
bool kbWriteSTEP(KBIn shape, const char *path, const char *_Nullable name);
bool kbWriteSTL(KBIn shape, const char *path, double deflection, bool ascii);

// MARK: - A STEP of several parts

// shapes, assemblies and uses of a shape are numbered, -1 for none
typedef struct KBDocument KBDocument;
KBDocument *_Nullable kbDocument(void);
void kbReleaseDocument(KBDocument *document);
int64_t kbDocumentAdd(KBDocument *document, KBIn shape, bool assembly);
int64_t kbDocumentNew(KBDocument *document);
int64_t kbDocumentPlace(KBDocument *document, int64_t assembly, int64_t shape, KBVector move);
bool kbDocumentHas(const KBDocument *document, int64_t label);
bool kbDocumentName(KBDocument *document, int64_t label, const char *name);
// linear, not sRGB
void kbDocumentColor(KBDocument *document, int64_t label, double red, double green, double blue);
void kbDocumentUpdate(KBDocument *document);
bool kbDocumentWrite(const KBDocument *document, const char *path);
KBDocument *_Nullable kbDocumentRead(const char *path);
// in metres, 0 when the document doesn't say
double kbDocumentUnit(const KBDocument *document);
// what an assembly holds, or the document itself for the label -1: -1 past the last one
int64_t kbDocumentItem(KBDocument *document, int64_t in, int32_t index);
bool kbDocumentIsAssembly(const KBDocument *document, int64_t label);
// what a use of a shape is a use of
int64_t kbDocumentUsed(KBDocument *document, int64_t label);
char *_Nullable kbDocumentNameOf(const KBDocument *document, int64_t label);
bool kbDocumentColorOf(const KBDocument *document, int64_t label, KBVector *color);
KBMade kbDocumentShape(const KBDocument *document, int64_t label);

// MARK: - Edges, for drawing

// a copy, for `kbEdgeSmoothness`
KBMade kbSmoothEdgesMarked(KBIn shape, double degrees);
// in the order of GeomAbs_Shape
int32_t kbEdgeSmoothness(KBIn edge);
KBNumbers kbEdgeMeshPoints(KBIn edge);
// four numbers each: where along the curve, then the point
KBNumbers kbEdgeDrawnPoints(KBIn edge, double angle, double deflection, int32_t atLeast);

// MARK: - Settings for the whole program

// 0 everything to 4 only failures
bool kbTraceLevel(int32_t level);
void kbUseAllCores(bool on);

#if defined(__clang__)
#pragma clang assume_nonnull end
#endif

#ifdef __cplusplus
}
#endif

#endif
