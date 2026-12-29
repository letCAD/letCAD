// Asking about shapes: sizes, distances, triangles, faces and edges.
#include "Bridge.hpp"

#include <BRepAdaptor_Curve.hxx>
#include <BRepAdaptor_Surface.hxx>
#include <BRepBndLib.hxx>
#include <BRepCheck_Analyzer.hxx>
#include <BRepClass3d_SolidClassifier.hxx>
#include <BRepClass_FaceClassifier.hxx>
#include <BRepExtrema_DistShapeShape.hxx>
#include <BRepGProp.hxx>
#include <BRepLProp_SLProps.hxx>
#include <BRepMesh_IncrementalMesh.hxx>
#include <BRepTools.hxx>
#include <BRep_Tool.hxx>
#include <Bnd_Box.hxx>
#include <GCPnts_AbscissaPoint.hxx>
#include <GCPnts_UniformAbscissa.hxx>
#include <GProp_GProps.hxx>
#include <GeomAPI_ProjectPointOnCurve.hxx>
#include <GeomAPI_ProjectPointOnSurf.hxx>
#include <Geom_Curve.hxx>
#include <Geom_Surface.hxx>
#include <Poly_Triangulation.hxx>
#include <Precision.hxx>
#include <TopExp_Explorer.hxx>
#include <TopLoc_Location.hxx>

#include <algorithm>

static TopAbs_ShapeEnum kindOf(int32_t kind) { return static_cast<TopAbs_ShapeEnum>(kind); }

// MARK: - Parts of a shape

int32_t kbKind(KBIn shape) { return static_cast<int32_t>(shape->shape.ShapeType()); }

int32_t kbCount(KBIn shape, int32_t kind) {
    return answer(int32_t(0), [&] { return int32_t(parts(shape->shape, kindOf(kind)).Extent()); });
}

KBShapes kbSubShapes(KBIn shape, int32_t kind) {
    return answer(KBShapes{nullptr, 0}, [&] {
        const ShapeMap all = parts(shape->shape, kindOf(kind));
        auto *shapes = allocate<KBMade>(all.Extent());
        for (int i = 0; i < all.Extent(); i++) shapes[i] = new KBShape{all(i + 1)};
        return KBShapes{shapes, all.Extent()};
    });
}

KBNumbers kbVertices(KBIn shape) {
    return answer(KBNumbers{nullptr, 0}, [&] {
        const ShapeMap all = parts(shape->shape, TopAbs_VERTEX);
        auto *points = allocate<KBVector>(all.Extent());
        for (int i = 0; i < all.Extent(); i++) points[i] = out(BRep_Tool::Pnt(TopoDS::Vertex(all(i + 1))).XYZ());
        return KBNumbers{&points->x, all.Extent()};
    });
}

// MARK: - Sizes

bool kbIsValid(KBIn shape) {
    return answer(false, [&] {
        // the check doesn't survive a face with no surface, as an imported mesh has
        const ShapeMap faces = parts(shape->shape, TopAbs_FACE);
        for (int i = 1; i <= faces.Extent(); i++) {
            TopLoc_Location place;
            if (BRep_Tool::Surface(TopoDS::Face(faces(i)), place).IsNull()) return false;
        }
        return bool(BRepCheck_Analyzer(shape->shape).IsValid());
    });
}

bool kbVolume(KBIn shape, double *result) {
    return answer(false, [&] {
        double sum = 0;
        for (TopExp_Explorer shells(shape->shape, TopAbs_SHELL); shells.More(); shells.Next()) {
            // the sum over the faces means nothing when they don't close
            if (!BRep_Tool::IsClosed(shells.Current())) return false;
            GProp_GProps inside;
            BRepGProp::VolumeProperties(shells.Current(), inside);
            sum += inside.Mass();  // below 0 for the inside of a hollow solid
        }
        *result = sum;
        return sum > 0;
    });
}

bool kbArea(KBIn shape, double *result) {
    return answer(false, [&] {
        GProp_GProps surface;
        BRepGProp::SurfaceProperties(shape->shape, surface);
        *result = surface.Mass();
        return *result >= 0;
    });
}

static bool corners(const Bnd_Box &box, KBBox *result) {
    if (box.IsVoid()) return false;
    box.Get(result->min.x, result->min.y, result->min.z, result->max.x, result->max.y, result->max.z);
    return true;
}

bool kbBounds(KBIn shape, KBBox *result) {
    return answer(false, [&] {
        Bnd_Box box;
        BRepBndLib::Add(shape->shape, box);
        return corners(box, result);
    });
}

bool kbTightBounds(KBIn shape, bool withTolerance, KBBox *result) {
    return answer(false, [&] {
        Bnd_Box box;
        BRepBndLib::AddOptimal(shape->shape, box, true, withTolerance);
        return corners(box, result);
    });
}

bool kbDistance(KBIn a, KBIn b, double deflection, KBDistance *result) {
    return answer(false, [&] {
        const BRepExtrema_DistShapeShape between(a->shape, b->shape, deflection);
        if (!between.IsDone() || between.NbSolution() < 1) return false;
        *result = {between.Value(), out(between.PointOnShape1(1).XYZ()), out(between.PointOnShape2(1).XYZ()), between.NbSolution()};
        return true;
    });
}

static int32_t side(TopAbs_State state) {
    switch (state) {
    case TopAbs_IN: return 0;
    case TopAbs_OUT: return 1;
    case TopAbs_ON: return 2;
    default: return 3;
    }
}

int32_t kbClassify(KBIn solid, KBVector at, double tolerance) {
    return answer(int32_t(3), [&] { return side(BRepClass3d_SolidClassifier(solid->shape, point(at), tolerance).State()); });
}

// MARK: - Triangles

bool kbMesh(KBIn shape, double linear, double angular, KBMesh *result) {
    float *points = nullptr;
    uint32_t *triangles = nullptr;
    const bool done = answer(false, [&] {
        if (!(linear >= Precision::Confusion()) || !(angular >= Precision::Angular())) return false;
        BRepMesh_IncrementalMesh(shape->shape, linear, false, angular, true);
        int32_t pointCount = 0, cornerCount = 0;
        for (TopExp_Explorer face(shape->shape, TopAbs_FACE); face.More(); face.Next()) {
            TopLoc_Location place;
            const auto mesh = BRep_Tool::Triangulation(TopoDS::Face(face.Current()), place);
            if (mesh.IsNull()) continue;
            pointCount += mesh->NbNodes();
            cornerCount += 3 * mesh->NbTriangles();
        }
        points = allocate<float>(size_t(pointCount) * 3);
        triangles = allocate<uint32_t>(cornerCount);
        float *p = points;
        uint32_t *t = triangles, first = 0;
        for (TopExp_Explorer face(shape->shape, TopAbs_FACE); face.More(); face.Next()) {
            TopLoc_Location place;
            const auto mesh = BRep_Tool::Triangulation(TopoDS::Face(face.Current()), place);
            if (mesh.IsNull()) continue;
            const gp_Trsf move = place.Transformation();
            for (int i = 1; i <= mesh->NbNodes(); i++) {
                const gp_Pnt node = mesh->Node(i).Transformed(move);
                *p++ = float(node.X());
                *p++ = float(node.Y());
                *p++ = float(node.Z());
            }
            // seen from outside, every triangle goes round the same way
            const bool flipped = (face.Current().Orientation() == TopAbs_REVERSED) != move.IsNegative();
            for (int i = 1; i <= mesh->NbTriangles(); i++) {
                int a, b, c;
                mesh->Triangle(i).Get(a, b, c);
                if (flipped) std::swap(b, c);
                *t++ = first + a - 1;
                *t++ = first + b - 1;
                *t++ = first + c - 1;
            }
            first += mesh->NbNodes();
        }
        *result = {points, pointCount, triangles, cornerCount};
        return true;
    });
    if (!done) {
        std::free(points);
        std::free(triangles);
    }
    return done;
}

// MARK: - Faces

bool kbFaceIsPlanar(KBIn face) {
    return answer(false, [&] { return BRepAdaptor_Surface(TopoDS::Face(face->shape), false).GetType() == GeomAbs_Plane; });
}

bool kbFaceNormal(KBIn face, KBVector *result) {
    return answer(false, [&] {
        const TopoDS_Face &on = TopoDS::Face(face->shape);
        double u0, u1, v0, v1;
        BRepTools::UVBounds(on, u0, u1, v0, v1);
        const BRepLProp_SLProps middle(BRepAdaptor_Surface(on), (u0 + u1) / 2, (v0 + v1) / 2, 1, Precision::Confusion());
        BRepLProp_SLProps here = middle;
        if (!here.IsNormalDefined()) return false;
        gp_Dir normal = here.Normal();
        if (on.Orientation() == TopAbs_REVERSED) normal.Reverse();
        *result = out(normal.XYZ());
        return true;
    });
}

double kbFaceArea(KBIn face, double tolerance) {
    return answer(0.0, [&] {
        GProp_GProps surface;
        BRepGProp::SurfaceProperties(face->shape, surface, tolerance);
        return surface.Mass();
    });
}

int32_t kbFaceClassify(KBIn face, KBVector at, double tolerance) {
    return answer(int32_t(3), [&] { return side(BRepClass_FaceClassifier(TopoDS::Face(face->shape), point(at), tolerance).State()); });
}

bool kbFaceProject(KBIn face, KBVector at, KBProjection *result) {
    return answer(false, [&] {
        // only on the part of the surface the face is cut from
        const TopoDS_Face &on = TopoDS::Face(face->shape);
        double u1, u2, v1, v2;
        BRepTools::UVBounds(on, u1, u2, v1, v2);
        const GeomAPI_ProjectPointOnSurf nearest(point(at), BRep_Tool::Surface(on), u1, u2, v1, v2);
        if (nearest.NbPoints() < 1) return false;
        double u, v;
        nearest.LowerDistanceParameters(u, v);
        *result = {out(nearest.NearestPoint().XYZ()), u, v, nearest.LowerDistance()};
        return true;
    });
}

// MARK: - Edges

static bool hasCurve(const TopoDS_Edge &edge) {
    double first, last;
    return !BRep_Tool::Degenerated(edge) && !BRep_Tool::Curve(edge, first, last).IsNull();
}

int32_t kbEdgeCurve(KBIn edge) {
    return answer(int32_t(GeomAbs_OtherCurve), [&] { return int32_t(BRepAdaptor_Curve(TopoDS::Edge(edge->shape)).GetType()); });
}

double kbEdgeLength(KBIn edge) {
    return answer(0.0, [&] {
        const TopoDS_Edge &on = TopoDS::Edge(edge->shape);
        return BRep_Tool::Degenerated(on) ? 0.0 : GCPnts_AbscissaPoint::Length(BRepAdaptor_Curve(on));
    });
}

bool kbEdgeRange(KBIn edge, double *first, double *last) {
    return answer(false, [&] {
        const TopoDS_Edge &on = TopoDS::Edge(edge->shape);
        if (!hasCurve(on)) return false;
        BRep_Tool::Range(on, *first, *last);
        return true;
    });
}

bool kbEdgePoint(KBIn edge, double at, KBVector *result) {
    return answer(false, [&] {
        const TopoDS_Edge &on = TopoDS::Edge(edge->shape);
        if (!hasCurve(on)) return false;
        *result = out(BRepAdaptor_Curve(on).Value(at).XYZ());
        return true;
    });
}

bool kbEdgeTangent(KBIn edge, double at, KBVector *result) {
    return answer(false, [&] {
        const TopoDS_Edge &on = TopoDS::Edge(edge->shape);
        if (!hasCurve(on)) return false;
        gp_Pnt here;
        gp_Vec along;
        BRepAdaptor_Curve(on).D1(at, here, along);
        if (along.Magnitude() < gp::Resolution()) return false;
        *result = out(along.Normalized().XYZ());
        return true;
    });
}

KBNumbers kbEdgePoints(KBIn edge, int32_t count) {
    return answer(KBNumbers{nullptr, 0}, [&] {
        const TopoDS_Edge &on = TopoDS::Edge(edge->shape);
        if (count < 2) return KBNumbers{nullptr, 0};
        // the tip of a cone or a sphere is an edge too, with every point in one place
        const BRepAdaptor_Curve curve(on);
        const double first = curve.FirstParameter(), last = curve.LastParameter();
        auto *points = allocate<KBVector>(count);
        for (int32_t i = 0; i < count; i++) points[i] = out(curve.Value(first + (last - first) * i / (count - 1)).XYZ());
        return KBNumbers{&points->x, count};
    });
}

KBNumbers kbEdgeEvenPoints(KBIn edge, int32_t count) {
    return answer(KBNumbers{nullptr, 0}, [&] {
        if (count < 2 || !hasCurve(TopoDS::Edge(edge->shape))) return KBNumbers{nullptr, 0};
        const BRepAdaptor_Curve curve(TopoDS::Edge(edge->shape));
        const GCPnts_UniformAbscissa even(curve, int(count));
        if (!even.IsDone() || even.NbPoints() != count) return KBNumbers{nullptr, 0};
        auto *points = allocate<KBVector>(count);
        for (int32_t i = 0; i < count; i++) points[i] = out(curve.Value(even.Parameter(i + 1)).XYZ());
        return KBNumbers{&points->x, count};
    });
}

double kbEdgeDistance(KBIn edge, KBVector to) {
    return answer(-1.0, [&] {
        double first, last;
        const auto curve = BRep_Tool::Curve(TopoDS::Edge(edge->shape), first, last);
        if (curve.IsNull()) return -1.0;
        const gp_Pnt from = point(to);
        // the nearest place may be an end, which isn't where the curve passes at a right angle
        double nearest = std::min(from.Distance(curve->Value(first)), from.Distance(curve->Value(last)));
        const GeomAPI_ProjectPointOnCurve along(from, curve, first, last);
        if (along.NbPoints() > 0) nearest = std::min(nearest, along.LowerDistance());
        return nearest;
    });
}

bool kbEdgeIsSeam(KBIn edge, KBIn face) {
    return answer(false, [&] { return bool(BRep_Tool::IsClosed(TopoDS::Edge(edge->shape), TopoDS::Face(face->shape))); });
}

KBNumbers kbEdgeFaces(KBIn edge, KBIn shape) {
    return answer(KBNumbers{nullptr, 0}, [&] {
        const ShapeMap faces = parts(shape->shape, TopAbs_FACE);
        auto *numbers = allocate<double>(faces.Extent());
        int32_t count = 0;
        for (int i = 1; i <= faces.Extent(); i++) {
            for (TopExp_Explorer its(faces(i), TopAbs_EDGE); its.More(); its.Next()) {
                if (!its.Current().IsSame(edge->shape)) continue;
                numbers[count++] = i - 1;
                break;
            }
        }
        return KBNumbers{numbers, count};
    });
}
